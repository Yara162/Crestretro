/* tsw-pad-bridge: read an evdev gamepad straight from the kernel and feed
 * RetroArch's "Network RetroPad" over local UDP, bypassing the Crestron
 * Android input framework that refuses to deliver gamepad input to apps.
 *
 * Robust: auto-detects the pad by name, and re-opens it when the Bluetooth
 * controller sleeps/reconnects (so it survives disconnects).
 *
 * Build: arm-linux-musleabihf-gcc -O2 -static -no-pie -s -o tsw-pad-bridge tsw-pad-bridge.c
 * Usage: tsw-pad-bridge [host] [port] [device]
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <sys/socket.h>
#include <sys/ioctl.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <linux/input.h>

#ifndef BTN_SOUTH
#define BTN_SOUTH 0x130
#endif

enum { R_B=0,R_Y=1,R_SELECT=2,R_START=3,R_UP=4,R_DOWN=5,R_LEFT=6,R_RIGHT=7,
       R_A=8,R_X=9,R_L=10,R_R=11,R_L2=12,R_R2=13,R_L3=14,R_R3=15 };
#define RETRO_DEVICE_JOYPAD 1
#define RETRO_DEVICE_ANALOG 5

struct remote_message { int port; int device; int index; int id; unsigned short state; };

static int sock;
static struct sockaddr_in dst;

static void send_msg(int device,int index,int id,int state){
    struct remote_message m; memset(&m,0,sizeof(m));
    m.port=0; m.device=device; m.index=index; m.id=id; m.state=(unsigned short)state;
    sendto(sock,&m,sizeof(m),0,(struct sockaddr*)&dst,sizeof(dst));
}
static void btn(int id,int p){ send_msg(RETRO_DEVICE_JOYPAD,0,id,p?1:0); }
static void analog(int idx,int ax,int v){ send_msg(RETRO_DEVICE_ANALOG,idx,ax,v&0xffff); }

static int map_key(int code){
    switch(code){
        case BTN_A: return R_B; case BTN_B: return R_A;
        case BTN_X: return R_Y; case BTN_Y: return R_X;
        case BTN_TL: return R_L; case BTN_TR: return R_R;
        case BTN_SELECT: return R_SELECT; case BTN_START: return R_START;
        case BTN_THUMBL: return R_L3; case BTN_THUMBR: return R_R3;
        default: return -1;
    }
}
static int scale_axis(int v,struct input_absinfo*ai){
    int lo=ai->minimum,hi=ai->maximum; if(hi<=lo)return 0;
    int mid=(lo+hi)/2,half=(hi-lo)/2; if(!half)return 0;
    long s=(long)(v-mid)*32767/half; if(s>32767)s=32767; if(s<-32767)s=-32767; return (int)s;
}
static int is_builtin(const char*n){
    return strstr(n,"aml_keypad")||strstr(n,"gpio_keypad")||strstr(n,"ft5x06")||
           strstr(n,"max44009")||strstr(n,"rn5t618")||strstr(n,"cec_input");
}
static int open_pad(const char*forced){
    if(forced) return open(forced,O_RDONLY);
    char path[64],name[256];
    /* pass 1: match by controller name */
    for(int i=0;i<32;i++){
        snprintf(path,sizeof(path),"/dev/input/event%d",i);
        int fd=open(path,O_RDONLY); if(fd<0)continue;
        name[0]=0; ioctl(fd,EVIOCGNAME(sizeof(name)),name);
        if(strstr(name,"8BitDo")||strstr(name,"X-Box")||strstr(name,"Xbox")||strstr(name,"Controller")){
            fprintf(stderr,"[bridge] using %s (%s)\n",path,name); return fd;
        }
        close(fd);
    }
    /* pass 2: any non-builtin device with gamepad buttons */
    for(int i=0;i<32;i++){
        snprintf(path,sizeof(path),"/dev/input/event%d",i);
        int fd=open(path,O_RDONLY); if(fd<0)continue;
        name[0]=0; ioctl(fd,EVIOCGNAME(sizeof(name)),name);
        unsigned long kb[(KEY_MAX/(8*sizeof(long)))+1]; memset(kb,0,sizeof(kb));
        ioctl(fd,EVIOCGBIT(EV_KEY,sizeof(kb)),kb);
        int gp=kb[BTN_SOUTH/(8*sizeof(long))]&(1UL<<(BTN_SOUTH%(8*sizeof(long))));
        if(gp && !is_builtin(name)){ fprintf(stderr,"[bridge] using %s (%s)\n",path,name); return fd; }
        close(fd);
    }
    return -1;
}

int main(int argc,char**argv){
    const char*host=(argc>1)?argv[1]:"127.0.0.1";
    int port=(argc>2)?atoi(argv[2]):55400;
    const char*dev=(argc>3)?argv[3]:NULL;
    sock=socket(AF_INET,SOCK_DGRAM,0);
    memset(&dst,0,sizeof(dst)); dst.sin_family=AF_INET; dst.sin_port=htons(port);
    inet_pton(AF_INET,host,&dst.sin_addr);
    setvbuf(stderr,NULL,_IOLBF,0);

    for(;;){
        int fd=open_pad(dev);
        if(fd<0){ sleep(2); continue; }
        struct input_absinfo lx,ly,rx,ry;
        memset(&lx,0,sizeof(lx));memset(&ly,0,sizeof(ly));memset(&rx,0,sizeof(rx));memset(&ry,0,sizeof(ry));
        ioctl(fd,EVIOCGABS(ABS_X),&lx); ioctl(fd,EVIOCGABS(ABS_Y),&ly);
        ioctl(fd,EVIOCGABS(ABS_RX),&rx); ioctl(fd,EVIOCGABS(ABS_RY),&ry);
        struct input_event ev;
        while(read(fd,&ev,sizeof(ev))==(int)sizeof(ev)){
            if(ev.type==EV_KEY){ int id=map_key(ev.code); if(id>=0) btn(id,ev.value); }
            else if(ev.type==EV_ABS){ switch(ev.code){
                case ABS_HAT0X: btn(R_LEFT,ev.value<0); btn(R_RIGHT,ev.value>0); break;
                case ABS_HAT0Y: btn(R_UP,ev.value<0); btn(R_DOWN,ev.value>0); break;
                case ABS_Z: btn(R_L2,ev.value>64); break;
                case ABS_RZ: btn(R_R2,ev.value>64); break;
                case ABS_X: analog(0,0,scale_axis(ev.value,&lx)); break;
                case ABS_Y: analog(0,1,scale_axis(ev.value,&ly)); break;
                case ABS_RX: analog(1,0,scale_axis(ev.value,&rx)); break;
                case ABS_RY: analog(1,1,scale_axis(ev.value,&ry)); break;
            } }
        }
        fprintf(stderr,"[bridge] device gone (%s), reopening...\n",strerror(errno));
        close(fd);
        if(dev) sleep(2);   /* forced node may reappear; wait and retry */
        else sleep(1);
    }
}
