/* No printer ID or file arguments. A deliberately invalid account may only
 * exercise broker TLS/authentication; no subscribe, certificate install or print. */
#include <dlfcn.h>
#include <string>
#include <iostream>
#include <functional>
#include <mutex>
#include <vector>
#include <thread>
#include <chrono>
#include <atomic>
int main(int argc,char**argv){
 if(argc!=4)return 2;
 auto module=dlopen(argv[1],RTLD_NOW|RTLD_LOCAL);if(!module)return 3;
 auto sym=[&](const char*n){void*p=dlsym(module,n);if(!p)std::_Exit(4);return p;};
 auto agent=((void*(*)(std::string))sym("bambu_network_create_agent"))(argv[2]);if(!agent)return 5;
 ((int(*)(void*,std::string))sym("bambu_network_set_config_dir"))(agent,argv[2]);
 ((int(*)(void*,std::string))sym("bambu_network_set_country_code"))(agent,"US");
 ((int(*)(void*,std::function<std::string()>))sym("bambu_network_set_get_country_code_fn"))(agent,[]{return "US";});
 ((int(*)(void*,std::string,std::string))sym("bambu_network_set_cert_file"))(agent,argv[3],"slicer_base64.cer");
 std::mutex lock;std::vector<std::function<void()>> queue;
 ((int(*)(void*,std::function<void(std::function<void()>)>))sym("bambu_network_set_queue_on_main_fn"))(agent,[&](std::function<void()>f){std::lock_guard<std::mutex>g(lock);queue.push_back(f);});
 std::atomic<bool> observed(false);std::atomic<int> code(-999),reason(-999);
 ((int(*)(void*,std::function<void(int,int)>))sym("bambu_network_set_on_server_connected_fn"))(agent,[&](int c,int r){code=c;reason=r;observed=true;});
 ((int(*)(void*))sym("bambu_network_start"))(agent);
 ((bool(*)(void*,bool,bool))sym("bambu_network_start_discovery"))(agent,false,false);
 const std::string login="{\"data\":{\"token\":\"deliberately-invalid-qa-token\",\"refresh_token\":\"\",\"user\":{\"uid\":\"0\",\"name\":\"QA\",\"account\":\"qa@example.invalid\"}}}";
 ((int(*)(void*,std::string))sym("bambu_network_change_user"))(agent,login);
 ((int(*)(void*))sym("bambu_network_update_cert"))(agent);
 int rc=((int(*)(void*))sym("bambu_network_connect_server"))(agent);
 std::cout<<"BROKER_CONNECT_RETURN="<<rc<<std::endl;
 for(int i=0;i<300&&!observed;i++){
  std::vector<std::function<void()>> pending;{std::lock_guard<std::mutex>g(lock);pending.swap(queue);}for(auto&f:pending)f();
  std::this_thread::sleep_for(std::chrono::milliseconds(100));
 }
 std::cout<<"BROKER_CALLBACK_OBSERVED="<<observed<<" CODE="<<code<<" REASON="<<reason<<std::endl;
 std::_Exit(observed?0:6);
}
