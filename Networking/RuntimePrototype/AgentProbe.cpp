#include <dlfcn.h>
#include <string>
#include <cstdio>
#include <cstdlib>
int main(int argc,char**argv){
 if(argc!=3)return 2;
 std::puts("BEFORE_ORIGINAL_SDK_LOAD");std::fflush(stdout);
 auto h=dlopen(argv[1],RTLD_NOW|RTLD_LOCAL);
 if(!h){std::fprintf(stderr,"DLOPEN_FAILED %s\n",dlerror());return 3;}
 std::puts("ORIGINAL_SDK_LOADED");std::fflush(stdout);
 auto create=reinterpret_cast<void*(*)(std::string)>(dlsym(h,"bambu_network_create_agent"));
 if(!create)return 4;
 void*agent=create(argv[2]);
 std::printf("AGENT_CREATED=%d\n",agent!=nullptr);std::fflush(stdout);
 std::_Exit(agent?0:5);
}
