// load HOST PORT CONNS THREADS SECONDS REQS_PER_CONN(0 = never close) PATH...: closed-loop HTTP/1.1 client
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>
#include <pthread.h>
#include <time.h>
#include <sys/epoll.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <arpa/inet.h>
#include <netdb.h>
struct conn { int fd, sent, path; long need, got; int hl; char h[1024]; };
static struct sockaddr_in sa; static int per, rpc, secs, npath; static char *reqs[16]; static int rl[16];
static long done_[64], bad_[64], conns_[64];
static double now(void){struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec+t.tv_nsec/1e9;}
static void put(struct conn*c){c->path=(c->path+1)%npath;c->need=-1;c->got=0;c->hl=0;c->sent++;if(send(c->fd,reqs[c->path],rl[c->path],MSG_NOSIGNAL)<0){}}
static void open_(int ep,struct conn*c,int id){c->fd=socket(AF_INET,SOCK_STREAM,0);int o=1;setsockopt(c->fd,IPPROTO_TCP,TCP_NODELAY,&o,sizeof o);struct linger l={1,0};setsockopt(c->fd,SOL_SOCKET,SO_LINGER,&l,sizeof l);if(connect(c->fd,(void*)&sa,sizeof sa)){perror("connect");exit(1);}struct epoll_event e={EPOLLIN,{.ptr=c}};epoll_ctl(ep,EPOLL_CTL_ADD,c->fd,&e);c->sent=0;conns_[id]++;put(c);}
static void*run(void*a){int id=(long)a,ep=epoll_create1(0);struct conn*cs=calloc(per,sizeof*cs);for(int i=0;i<per;i++){cs[i].path=i;open_(ep,&cs[i],id);}
 static __thread char b[262144];struct epoll_event ev[256];double end=now()+secs;
 while(now()<end){int n=epoll_wait(ep,ev,256,100);for(int i=0;i<n;i++){struct conn*c=ev[i].data.ptr;ssize_t r=recv(c->fd,b,sizeof b,MSG_DONTWAIT);
  if(r<=0){if(r<0&&errno==EAGAIN)continue;bad_[id]++;close(c->fd);open_(ep,c,id);continue;}
  if(c->need<0){int k=r<(ssize_t)sizeof c->h-1-c->hl?r:(int)sizeof c->h-1-c->hl;memcpy(c->h+c->hl,b,k);c->hl+=k;c->h[c->hl]=0;c->got+=r;char*e=strstr(c->h,"\r\n\r\n");if(!e)continue;char*l=strcasestr(c->h,"content-length:");if(!l){bad_[id]++;close(c->fd);open_(ep,c,id);continue;}if(memcmp(c->h+9,"200",3))bad_[id]++;c->need=(e+4-c->h)+atol(l+15);}
  else c->got+=r;
  if(c->got>=c->need){done_[id]++;if(rpc&&c->sent>=rpc){close(c->fd);open_(ep,c,id);}else put(c);}}}
 return 0;}
int main(int ac,char**v){struct hostent*h=gethostbyname(v[1]);sa.sin_family=AF_INET;sa.sin_port=htons(atoi(v[2]));memcpy(&sa.sin_addr,h->h_addr,4);int nc=atoi(v[3]),nt=atoi(v[4]);secs=atoi(v[5]);rpc=atoi(v[6]);per=nc/nt;for(int i=7;i<ac;i++){rl[npath]=asprintf(&reqs[npath],"GET %s HTTP/1.1\r\nHost: localhost\r\n\r\n",v[i]);npath++;}
 pthread_t t[64];for(long i=0;i<nt;i++)pthread_create(&t[i],0,run,(void*)i);long d=0,b=0,c=0;for(int i=0;i<nt;i++){pthread_join(t[i],0);d+=done_[i];b+=bad_[i];c+=conns_[i];}
 printf("rps %.0f conns/s %.0f bad %ld\n",(double)d/secs,(double)c/secs,b);}
