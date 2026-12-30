/* tsw-keys: read the panel's side hard-keys straight from evdev (no getevent
 * pipe buffering, so presses act instantly) and run the mapped action.
 *   Home (KEY_HOME)        -> bring RetroArch to front (reorder, no reload)
 *   Light (KEY_MUTE)       -> re-enumerate the wired controller (rebind+VBUS).
 *                             Rebind ALONE is reliable; do NOT prefix am-start
 *                             (the Home combo crashed the panel). Script self-
 *                             guards (skip if pad present / too early in boot).
 *   Up (KEY_VOLUMEUP)      -> volume up
 *   Down (KEY_VOLUMEDOWN)  -> volume down
 * Build: arm-linux-musleabihf-gcc -O2 -static -no-pie -s -o tsw-keys tsw-keys.c
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <dirent.h>
#include <sys/ioctl.h>
#include <linux/input.h>
#include <signal.h>

#ifndef KEY_HOME
#define KEY_HOME 102
#endif

/* Reorder-to-front when RetroArch is alive; a fresh launch after a crash still gets
 * our config (right UI + network-remote so the controller works). */
static const char *RA =
  "am start --activity-reorder-to-front -n com.retroarch.ra32/com.retroarch.browser.retroactivity.RetroActivityFuture "
  "-e CONFIGFILE /mnt/sdcard/RetroArch/retroarch.cfg";
/* Light re-enumerates the wired controller. Rebind only, never with am-start. */
static const char *RECONNECT = "sh /data/tsw-reconnect.sh";
static const char *VUP = "input keyevent 24";
static const char *VDN = "input keyevent 25";

/* run a command detached so we never block reading the device */
static void run(const char *cmd){
    if (fork()==0){
        setsid();
        execl("/system/bin/sh","sh","-c",cmd,(char*)0);
        _exit(127);
    }
}

static int is_builtin(const char*n){
    return !strstr(n,"ft5x06"); /* side keys live on the ft5x06 touch device */
}

static int open_keys(void){
    char path[64], name[256];
    for(int i=0;i<32;i++){
        snprintf(path,sizeof(path),"/dev/input/event%d",i);
        int fd=open(path,O_RDONLY); if(fd<0) continue;
        name[0]=0; ioctl(fd,EVIOCGNAME(sizeof(name)),name);
        if(!is_builtin(name)){ fprintf(stderr,"[keys] using %s (%s)\n",path,name); return fd; }
        close(fd);
    }
    return -1;
}

int main(void){
    setvbuf(stderr,NULL,_IOLBF,0);
    /* reap finished children */
    signal(SIGCHLD, SIG_IGN);
    for(;;){
        int fd=open_keys();
        if(fd<0){ sleep(2); continue; }
        struct input_event ev;
        while(read(fd,&ev,sizeof(ev))==(int)sizeof(ev)){
            if(ev.type!=EV_KEY || ev.value!=1) continue;   /* key down only */
            switch(ev.code){
                case KEY_HOME:       run(RA);        break;
                case KEY_MUTE:       run(RECONNECT); break;
                case KEY_VOLUMEUP:   run(VUP); break;
                case KEY_VOLUMEDOWN: run(VDN); break;
            }
        }
        close(fd); sleep(1);
    }
}
