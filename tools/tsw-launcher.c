/* tsw-launcher: a tiny localhost HTTP server that is the games menu.
 * Scans the ROM folders, serves a touch game-grid (index.html) + /games.json,
 * and on /launch?i=N force-stops RetroArch and fresh-launches that game with its
 * core (a fresh launch keeps the controller working and dodges the menu-load crash).
 * Build: arm-linux-musleabihf-gcc -O2 -static -no-pie -s -o tsw-launcher tsw-launcher.c
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <unistd.h>
#include <fcntl.h>
#include <dirent.h>
#include <signal.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <sys/time.h>
#include <sys/stat.h>

#define PORT 8080
#define CFG  "/mnt/sdcard/RetroArch/retroarch.cfg"
#define RA   "com.retroarch.ra32/com.retroarch.browser.retroactivity.RetroActivityFuture"
#define HTML "/data/launcher/index.html"
#define ROMS "/mnt/sdcard/RetroArch/roms"

typedef struct { char *sys, *name, *path, *core; } Game;
static Game *games = NULL;
static int ngames = 0, cap = 0;

static const char *core_for(const char *sys){
    if(!strcmp(sys,"SNES"))    return "/data/data/com.retroarch.ra32/cores/snes9x2010_libretro_android.so";
    if(!strcmp(sys,"Genesis")) return "/data/data/com.retroarch.ra32/cores/genesis_plus_gx_libretro_android.so";
    if(!strcmp(sys,"N64"))     return "/data/data/com.retroarch.ra32/cores/mupen64plus_next_gles2_libretro_android.so";
    return "";
}

static int cmp(const void *a, const void *b){
    return strcasecmp(((Game*)a)->name, ((Game*)b)->name);
}

static void scan_dir(const char *sys){
    char dir[256]; snprintf(dir,sizeof(dir),"%s/%s",ROMS,sys);
    DIR *d=opendir(dir); if(!d) return;
    struct dirent *e;
    while((e=readdir(d))){
        if(e->d_name[0]=='.') continue;
        if(!strcmp(e->d_name,"lost+found")) continue;
        char full[512]; snprintf(full,sizeof(full),"%s/%s",dir,e->d_name);
        struct stat st; if(stat(full,&st)||!S_ISREG(st.st_mode)) continue;
        if(ngames==cap){ cap=cap?cap*2:1024; games=realloc(games,cap*sizeof(Game)); }
        games[ngames].sys=strdup(sys);
        games[ngames].name=strdup(e->d_name);
        games[ngames].path=strdup(full);
        games[ngames].core=strdup(core_for(sys));
        ngames++;
    }
    closedir(d);
}

/* JSON-escape into out (quotes, backslash, control chars) */
static void json_puts(FILE *f, const char *s){
    for(;*s;s++){
        unsigned char c=*s;
        if(c=='"'||c=='\\') { fputc('\\',f); fputc(c,f); }
        else if(c<0x20)     fprintf(f,"\\u%04x",c);
        else                fputc(c,f);
    }
}

static char *games_json(size_t *len){
    char *buf; size_t sz;
    FILE *f=open_memstream(&buf,&sz);
    fputc('[',f);
    for(int i=0;i<ngames;i++){
        if(i) fputc(',',f);
        fprintf(f,"{\"i\":%d,\"sys\":\"%s\",\"name\":\"",i,games[i].sys);
        /* strip trailing extension for display */
        char nm[256]; strncpy(nm,games[i].name,sizeof(nm)-1); nm[sizeof(nm)-1]=0;
        char *dot=strrchr(nm,'.'); if(dot) *dot=0;
        json_puts(f,nm);
        fputc('"',f); fputc('}',f);
    }
    fputc(']',f);
    fclose(f); *len=sz; return buf;
}

static void send_hdr(int c, const char *status, const char *ctype, size_t len){
    char h[256];
    int n=snprintf(h,sizeof(h),
        "HTTP/1.0 %s\r\nContent-Type: %s\r\nContent-Length: %zu\r\n"
        "Connection: close\r\nCache-Control: no-cache\r\n\r\n", status, ctype, len);
    write(c,h,n);
}

static void send_file(int c, const char *path, const char *ctype){
    int fd=open(path,O_RDONLY);
    if(fd<0){ const char*m="not found"; send_hdr(c,"404 Not Found","text/plain",9); write(c,m,9); return; }
    struct stat st; fstat(fd,&st);
    send_hdr(c,"200 OK",ctype,st.st_size);
    char b[8192]; ssize_t r;
    while((r=read(fd,b,sizeof(b)))>0) write(c,b,r);
    close(fd);
}

static void launch(int i){
    if(i<0||i>=ngames) return;
    if(fork()==0){
        setsid();
        /* core, rom, cfg passed as $1,$2,$3 so spaces/quotes in names are safe */
        execl("/system/bin/sh","sh","-c",
          "am force-stop com.retroarch.ra32; sleep 1; "
          "am start -n " RA " -e LIBRETRO \"$1\" -e ROM \"$2\" -e CONFIGFILE \"$3\"",
          "sh", games[i].core, games[i].path, CFG, (char*)0);
        _exit(127);
    }
}

int main(void){
    signal(SIGCHLD,SIG_IGN);
    signal(SIGPIPE,SIG_IGN);
    scan_dir("SNES"); scan_dir("Genesis"); scan_dir("N64");
    if(ngames) qsort(games,ngames,sizeof(Game),cmp);
    fprintf(stderr,"[launcher] %d games\n",ngames);

    int s=socket(AF_INET,SOCK_STREAM,0);
    int one=1; setsockopt(s,SOL_SOCKET,SO_REUSEADDR,&one,sizeof(one));
    struct sockaddr_in a={0}; a.sin_family=AF_INET; a.sin_port=htons(PORT);
    a.sin_addr.s_addr=htonl(INADDR_LOOPBACK);
    if(bind(s,(void*)&a,sizeof(a))||listen(s,16)){ perror("bind"); return 1; }
    fprintf(stderr,"[launcher] http://127.0.0.1:%d/\n",PORT);

    for(;;){
        int c=accept(s,0,0); if(c<0) continue;
        /* one child per connection: an idle pre-connect can't stall the server */
        if(fork()){ close(c); continue; }
        close(s);
        struct timeval tv={5,0};
        setsockopt(c,SOL_SOCKET,SO_RCVTIMEO,&tv,sizeof(tv));
        char req[2048]={0}; int rn=read(c,req,sizeof(req)-1);
        if(rn<=0){ close(c); _exit(0); }
        if(strncmp(req,"GET ",4)){ close(c); _exit(0); }
        char *path=req+4, *sp=strchr(path,' '); if(sp) *sp=0;
        if(!strcmp(path,"/")||!strncmp(path,"/index",6)){
            send_file(c,HTML,"text/html; charset=utf-8");
        } else if(!strcmp(path,"/games.json")){
            size_t len; char *j=games_json(&len);
            send_hdr(c,"200 OK","application/json",len); write(c,j,len); free(j);
        } else if(!strncmp(path,"/launch?i=",10)){
            launch(atoi(path+10));
            const char *m="ok"; send_hdr(c,"200 OK","text/plain",2); write(c,m,2);
        } else {
            const char *m="404"; send_hdr(c,"404 Not Found","text/plain",3); write(c,m,3);
        }
        close(c); _exit(0);
    }
}
