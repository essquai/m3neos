typedef unsigned long long u64;
extern void Hello__Lock(void), Hello__Unlock(void), Hello__StRel(void), Hello__StSeq(void),
            Hello__StRlx(void), Hello__LdAcq(void), Hello__FnRlx(void), Hello__FnSeq(void);
static inline u64 tsc(void){ unsigned a,d; __asm__ volatile("lfence; rdtsc":"=a"(a),"=d"(d)::"memory"); return ((u64)d<<32)|a; }
static long sys3(long n,long a,long b,long c){ long r; __asm__ volatile("int $0x80":"=a"(r):"0"(n),"b"(a),"c"(b),"d"(c):"memory"); return r; }
void putc(int c){ char ch=c; sys3(4,1,(long)&ch,1); }
void exit(int c){ sys3(1,c,0,0); for(;;); }
static void pr(const char*s){ while(*s) putc(*s++); }
static void pn(unsigned n){ char b[24]; int i=0; if(!n) b[i++]='0'; while(n){ b[i++]='0'+n%10; n/=10;} while(i) putc(b[--i]); }
#define NB 24
#define N (1<<NB)
#define BENCH(name, body) { u64 best=~0ULL; for(int r=0;r<5;r++){ u64 t0=tsc(); for(int i=0;i<N;i++){ body; } u64 t=tsc()-t0; if(t<best) best=t; } \
  pr(name); pr(": "); { unsigned t10=(unsigned)((best*10)>>NB); pn(t10/10); pr("."); pn(t10%10); } pr(" cycles\n"); }
void _start(void){
  BENCH("empty loop           ", __asm__ volatile(""));
  BENCH("Lock+Unlock pair     ", Hello__Lock(); Hello__Unlock());
  BENCH("Unlock (release st)  ", Hello__Unlock());
  BENCH("StRlx                ", Hello__StRlx());
  BENCH("StRel                ", Hello__StRel());
  BENCH("StSeq                ", Hello__StSeq());
  BENCH("LdAcq                ", Hello__LdAcq());
  BENCH("FnRlx                ", Hello__FnRlx());
  BENCH("FnSeq                ", Hello__FnSeq());
  exit(0);
}
