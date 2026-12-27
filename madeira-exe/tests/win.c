#include <windows.h>
#include <stdio.h>
#ifdef GUI
static LRESULT CALLBACK W(HWND h,UINT m,WPARAM w,LPARAM l){ if(m==WM_PAINT){PAINTSTRUCT p;HDC d=BeginPaint(h,&p);char dir[260],s[400];GetCurrentDirectoryA(260,dir);sprintf(s,"GUI %d-bit OK - %s",(int)sizeof(void*)*8,dir);TextOutA(d,20,30,s,lstrlenA(s));EndPaint(h,&p);} if(m==WM_DESTROY)PostQuitMessage(0); return DefWindowProcA(h,m,w,l);}
int WINAPI WinMain(HINSTANCE i,HINSTANCE p,LPSTR c,int n){FILE*f=fopen("ran.txt","a");fprintf(f,"gui%d\n",(int)sizeof(void*)*8);fclose(f);WNDCLASSA k={0};k.lpfnWndProc=W;k.hInstance=i;k.lpszClassName="T";k.hbrBackground=(HBRUSH)6;RegisterClassA(&k);CreateWindowA("T","Topil (test)",WS_OVERLAPPEDWINDOW|WS_VISIBLE,150,120,560,240,0,0,i,0);MSG m;while(GetMessageA(&m,0,0,0)){TranslateMessage(&m);DispatchMessageA(&m);}return 0;}
#else
int main(void){char d[260];GetCurrentDirectoryA(260,d);FILE*f=fopen("ran.txt","a");fprintf(f,"console%d\n",(int)sizeof(void*)*8);fclose(f);printf("Console %d-bit OK - %s\n",(int)sizeof(void*)*8,d);return 7;}
#endif
