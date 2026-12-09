// Original Bambu Studio network-module ABI. No LAN connection, no warning bypass.
// All credentials and mappings arrive over a private stdin pipe, never argv/logs.
#include "../VendorABI/bambu_networking.hpp"
#include <dlfcn.h>
#include <iostream>
#include <thread>
#include <chrono>
#include <mutex>
#include <atomic>
#include <regex>
#include <algorithm>
#include <cstdlib>
#include <set>
#include <exception>
#include <system_error>
#include <typeinfo>
#include <cstring>
// Restricted request framing, not a general JSON parser. Only known matching
// fields can appear; no escape sequences or command/print/sequence keys. The
// actual command and sequence are appended by this executable, never its caller.
static bool safeNozzleBody(const std::string& body){
 if(body.size()<2||body.size()>32768||body.front()!='{'||body.back()!='}')return false;
 const std::set<std::string> keys={"version","calibration","extrude_cali_manual_mode","filament_seq","ams_mapping","fila_info","nozzle_info","group_info","id","direction","group","nozzle_d","nozzle_v","cate","color","pos","wear","ext","dia","vol"};
 std::vector<char> brackets;bool quoted=false;size_t start=0;
 for(size_t i=0;i<body.size();i++){
  unsigned char c=body[i];if(c<32||c>126||c=='\\')return false;
  if(c=='"'){
   if(!quoted){quoted=true;start=i+1;}
   else{quoted=false;size_t next=i+1;while(next<body.size()&&body[next]==' ')next++;
    if(next<body.size()&&body[next]==':'&&!keys.count(body.substr(start,i-start)))return false;}
   continue;
  }
  if(quoted)continue;
  if(c=='{'||c=='[')brackets.push_back(c);
  if(c=='}'||c==']'){
   if(brackets.empty()||(c=='}'&&brackets.back()!='{')||(c==']'&&brackets.back()!='['))return false;
   brackets.pop_back();if(brackets.empty()&&i+1!=body.size())return false;
  }
 }
 return !quoted&&brackets.empty();
}
int main(int argc,char**argv){
 std::set_terminate([]{
  try {if(auto error=std::current_exception())std::rethrow_exception(error);}
  catch(const std::regex_error&e){std::cout<<"SV_TRANSPORT_PHASE EXCEPTION_REGEX "<<int(e.code())<<std::endl;}
  catch(const std::system_error&e){std::cout<<"SV_TRANSPORT_PHASE EXCEPTION_SYSTEM "<<e.code().value()<<std::endl;}
  catch(const std::bad_alloc&){std::cout<<"SV_TRANSPORT_PHASE EXCEPTION_ALLOCATION"<<std::endl;}
  catch(const std::exception&e){
   std::cout<<"SV_TRANSPORT_PHASE EXCEPTION_TYPE "<<typeid(e).name()<<std::endl;
   // Only fixed operation/error labels, never vendor text, signed URLs or JSON.
   const char*text=e.what();
   for(const auto*word:{"epoll","eventfd","timerfd","pipe","socket","open","assign","Bad file descriptor","Invalid argument","Function not implemented","Operation not permitted","Too many open files","No such file or directory","Protocol not supported","Operation not supported"})
    if(std::strstr(text,word))std::cout<<"SV_TRANSPORT_PHASE EXCEPTION_LABEL "<<word<<std::endl;
  }
  catch(...){std::cout<<"SV_TRANSPORT_PHASE EXCEPTION_OTHER"<<std::endl;}
  std::_Exit(91);
 });

 if(argc==2&&std::string(argv[1])=="--capabilities"){
  std::cout<<"DW_BRIDGE_CAPABILITIES protocol=5 transfer_cancel=1 nozzle_query_in_session=1"<<std::endl;return 0;
 }
 if(argc!=4 && !(argc==5 && (std::string(argv[4])=="--check"||std::string(argv[4])=="--nozzle-map")))return 2;
 const bool checkOnly=argc==5&&std::string(argv[4])=="--check",nozzleOnly=argc==5&&std::string(argv[4])=="--nozzle-map";
 std::cout<<"SV_TRANSPORT_PHASE 1"<<std::endl;
 auto module=dlopen(argv[1],RTLD_NOW|RTLD_LOCAL);if(!module)return 3;
 auto symbol=[&](const char*name){auto p=dlsym(module,name);if(!p)std::_Exit(4);return p;};
 auto create=(void*(*)(std::string))symbol("bambu_network_create_agent");
 auto agent=create(argv[2]);if(!agent)return 5;
 std::cout<<"SV_TRANSPORT_PHASE 2"<<std::endl;
 const std::string country=std::getenv("BBL_REGION")&&std::string(std::getenv("BBL_REGION"))=="CN" ? "CN":"US";
 auto config=(int(*)(void*,std::string))symbol("bambu_network_set_config_dir");config(agent,argv[2]);
 ((int(*)(void*,std::string))symbol("bambu_network_set_country_code"))(agent,country);
 ((int(*)(void*,std::function<std::string()>))symbol("bambu_network_set_get_country_code_fn"))(agent,[country]{return country;});
 ((int(*)(void*,std::string,std::string))symbol("bambu_network_set_cert_file"))(agent,argv[3],"slicer_base64.cer");
 ((int(*)(void*,std::map<std::string,std::string>))symbol("bambu_network_set_extra_http_header"))(agent,{{"X-BBL-Client-Type","slicer"},{"X-BBL-Client-Name","STLViewer"},{"X-BBL-Client-Version","1.0.1"},{"X-BBL-OS-Type","ios"},{"X-BBL-Language","de-DE"}});
 std::mutex mutex;std::vector<std::function<void()>> queue;
 ((int(*)(void*,std::function<void(std::function<void()>)>))symbol("bambu_network_set_queue_on_main_fn"))(agent,[&](std::function<void()> work){std::lock_guard<std::mutex> lock(mutex);queue.push_back(std::move(work));});
 auto pump=[&]{std::vector<std::function<void()>> pending;{std::lock_guard<std::mutex> lock(mutex);pending.swap(queue);}for(auto&fn:pending)fn();std::this_thread::sleep_for(std::chrono::milliseconds(100));};
 std::cout<<"SV_TRANSPORT_PHASE 3"<<std::endl;
 ((int(*)(void*))symbol("bambu_network_start"))(agent);
 ((bool(*)(void*,bool,bool))symbol("bambu_network_start_discovery"))(agent,false,false);
 std::cout<<"SV_TRANSPORT_PHASE 4"<<std::endl;
 // The module already owns background threads. EOF means cancelled before
 // authentication; avoid C++/module destructor races, as on normal completion.
 std::string login,target;std::getline(std::cin,login);std::getline(std::cin,target);if(login.empty()||target.empty())std::_Exit(6);
 ((int(*)(void*,std::string))symbol("bambu_network_change_user"))(agent,login);std::fill(login.begin(),login.end(),'\0');
 std::cout<<"SV_TRANSPORT_PHASE 5"<<std::endl;
 ((int(*)(void*))symbol("bambu_network_update_cert"))(agent);
 std::cout<<"SV_TRANSPORT_PHASE 6"<<std::endl;
 unsigned http=0;std::string response;
 ((int(*)(void*,unsigned*,std::string*))symbol("bambu_network_get_user_print_info"))(agent,&http,&response);
 std::fill(response.begin(),response.end(),'\0');if(http!=200){std::cout<<"DW_AUTH_HTTP "<<http<<std::endl;std::_Exit(7);}
 std::cout<<"SV_TRANSPORT_PHASE 7"<<std::endl;
 auto connected=(bool(*)(void*))symbol("bambu_network_is_server_connected");
 ((int(*)(void*))symbol("bambu_network_connect_server"))(agent);
 std::cout<<"SV_TRANSPORT_PHASE 8"<<std::endl;
 for(int i=0;i<150&&!connected(agent);i++)pump();if(!connected(agent))std::_Exit(8);
 std::cout<<"SV_TRANSPORT_PHASE 9"<<std::endl;
 std::atomic<bool> idle(false);
 std::atomic<bool> nozzleReceived(false);std::mutex nozzleMutex;std::string nozzleSequence,nozzleResponse;
 std::string deviceState;bool errorKnown=false,errorFree=false;std::mutex stateMutex;std::atomic<unsigned> messageCount(0),targetCount(0);
 const std::regex statePattern(R"rx("gcode_state"\s*:\s*"([^"]+)")rx"),errorPattern(R"rx("print_error"\s*:\s*([0-9]+))rx");
 ((int(*)(void*,std::function<void(std::string,std::string)>))symbol("bambu_network_set_on_message_fn"))(agent,[&](std::string device,std::string message){
  messageCount++;if(device!=target)return;targetCount++;std::lock_guard<std::mutex> stateLock(stateMutex);std::smatch match;
  {std::lock_guard<std::mutex> lock(nozzleMutex);
   if(!nozzleSequence.empty()&&std::regex_search(message,std::regex("\"command\"\\s*:\\s*\"get_auto_nozzle_mapping\""))&&
      std::regex_search(message,std::regex("\"sequence_id\"\\s*:\\s*(\""+nozzleSequence+"\"|"+nozzleSequence+")(?=\\s*[,}])"))){nozzleResponse=message;nozzleReceived=true;}
  }
  if(std::regex_search(message,match,statePattern))deviceState=match[1];
  if(std::regex_search(message,match,errorPattern)){errorKnown=true;errorFree=match[1]=="0";}
  idle=(deviceState=="IDLE"||deviceState=="FINISH"||(deviceState=="FAILED"&&errorKnown&&errorFree))&&(!errorKnown||errorFree);
 });
 std::cout<<"SV_TRANSPORT_PHASE 10"<<std::endl;
 ((int(*)(void*,std::string))symbol("bambu_network_start_subscribe"))(agent,"app");
 std::cout<<"SV_TRANSPORT_PHASE 11"<<std::endl;
 ((int(*)(void*,std::string))symbol("bambu_network_set_user_selected_machine"))(agent,target);
 std::cout<<"SV_TRANSPORT_PHASE 12"<<std::endl;
 auto send=(int(*)(void*,std::string,std::string,int,int))symbol("bambu_network_send_message");
 auto cert=(void(*)(void*,std::string,bool))symbol("bambu_network_install_device_cert");
 // Subscription is asynchronous. An immediate pushall can return -2 and gets
 // lost; keep pumping and retry this READ-ONLY request after subscription settles.
 for(int i=0;i<300&&!idle;i++){
  if(i%30==0){
   if(i==0)std::cout<<"SV_TRANSPORT_PHASE 13"<<std::endl;
   cert(agent,target,false);
   if(i==0)std::cout<<"SV_TRANSPORT_PHASE 14"<<std::endl;
   send(agent,target,"{\"pushing\":{\"sequence_id\":\""+std::to_string(701+i)+"\",\"command\":\"pushall\",\"version\":1,\"push_target\":1}}",1,0);
  }
  if(i==0)std::cout<<"SV_TRANSPORT_PHASE 15"<<std::endl;
  pump();
 }
 if(!idle){
  if(checkOnly){std::lock_guard<std::mutex> lock(stateMutex);const std::set<std::string> states={"IDLE","FINISH","FAILED","RUNNING","PREPARE","PAUSE","SLICING"};
   std::cout<<"SV_TRANSPORT_PHASE STATUS "<<(states.count(deviceState)?deviceState:"UNKNOWN")<<" MESSAGES "<<messageCount.load()<<" TARGET "<<targetCount.load()<<std::endl;}
  std::_Exit(9);
 }
 std::cout<<(checkOnly?"DW_READY":nozzleOnly?"DW_READY_NOZZLE":"DW_READY_V5")<<std::endl;
 if(checkOnly)std::_Exit(0); // Diagnostic mode cannot reach any start command.
 auto queryNozzles=[&]{
  std::string sequence,body;std::getline(std::cin,sequence);std::getline(std::cin,body);
  if(!std::regex_match(sequence,std::regex("[0-9]{1,18}"))||!safeNozzleBody(body))std::_Exit(13);
  {std::lock_guard<std::mutex> lock(nozzleMutex);nozzleSequence=sequence;nozzleResponse.clear();nozzleReceived=false;}
  const std::string query="{\"print\":"+body.substr(0,body.size()-1)+",\"command\":\"get_auto_nozzle_mapping\",\"sequence_id\":\""+sequence+"\"}}";
  cert(agent,target,false);for(int i=0;i<10;i++)pump();
  if(send(agent,target,query,1,0)!=0)std::_Exit(14);
  for(int i=0;i<150&&!nozzleReceived;i++)pump();if(!nozzleReceived)std::_Exit(15);
  // Private pipe only. Hex keeps any multiline vendor JSON framed; consumers
  // must parse/whitelist response fields and must never log this raw payload.
  std::string hex;const char* digits="0123456789abcdef";
  {std::lock_guard<std::mutex> lock(nozzleMutex);for(unsigned char c:nozzleResponse){hex+=digits[c>>4];hex+=digits[c&15];}}
  std::cout<<"DW_NOZZLE_REPLY_HEX "<<hex<<std::endl;
 };
 if(nozzleOnly){std::string command;std::getline(std::cin,command);if(command!="QUERY_NOZZLES")std::_Exit(13);queryNozzles();std::_Exit(0);}
 // The app revalidates the account, immutable file, bed, AMS and nozzles NOW.
 std::string go,file,configFile,name,plate,mapping,mapping2,info,bed,nozzles,nozzleMapping,dispatchToken,options;
 std::getline(std::cin,go);
 for(int query=0;go=="QUERY_NOZZLES"&&query<3;query++){queryNozzles();std::getline(std::cin,go);}
 if(go!="GO5")std::_Exit(10);
 std::getline(std::cin,file);std::getline(std::cin,configFile);std::getline(std::cin,name);std::getline(std::cin,plate);
 std::getline(std::cin,mapping);std::getline(std::cin,mapping2);std::getline(std::cin,info);
 std::getline(std::cin,bed);std::getline(std::cin,nozzles);std::getline(std::cin,nozzleMapping);
 std::getline(std::cin,dispatchToken);std::getline(std::cin,options);
 if(!std::regex_match(options,std::regex("[01]{6}"))||!std::regex_match(plate,std::regex("[1-9][0-9]{0,3}"))||std::stoi(plate)>1000)std::_Exit(18);
 // Drain queued device updates before using the idle evidence again.
 for(int i=0;i<5;i++)pump();
 if(!std::regex_match(dispatchToken,std::regex("[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}")))std::_Exit(17);
 // AP matching is a bounded numeric JSON vector. It is never a command or
 // arbitrary SDK JSON. Empty is the normal X1C/H2D path.
 if(!nozzleMapping.empty()){
  if(nozzleMapping.size()>512||!std::regex_match(nozzleMapping,std::regex("\\[(-1|[0-9]{1,5})(,(-1|[0-9]{1,5})){0,63}\\]")))std::_Exit(16);
  const std::regex number("-?[0-9]+");
  for(auto it=std::sregex_iterator(nozzleMapping.begin(),nozzleMapping.end(),number);it!=std::sregex_iterator();++it)if(std::stoi(it->str())>65535)std::_Exit(16);
 }
 // Human-readable job names are supplied by the app; an internal DW_ prefix
 // is not a dispatch permission. Preserve structural/input checks instead.
 const bool validName=!name.empty()&&name.size()<=240&&std::none_of(name.begin(),name.end(),[](unsigned char c){return c<32||c==127;});
 if(!idle||file.empty()||configFile.empty()||configFile==file||!validName||(bed!="hot_plate"&&bed!="textured_plate"&&bed!="cool_plate"&&bed!="eng_plate"&&bed!="supertack_plate"&&bed!="3d_effect_plate"))std::_Exit(11);
 BBL::PrintParams p{};p.dev_id=target;p.task_name=name;p.project_name=name;p.preset_name=name;
 p.filename=file;p.config_filename=configFile;p.plate_index=std::stoi(plate);p.connection_type="cloud";p.print_type="from_normal";
 p.task_use_ams=true;p.ams_mapping=mapping;p.ams_mapping2=mapping2;p.ams_mapping_info=info;
 p.task_bed_type=bed;p.nozzles_info=nozzles;p.nozzle_mapping=nozzleMapping;p.task_bed_leveling=options[0]=='1';p.task_flow_cali=options[1]=='1';p.task_vibration_cali=options[2]=='1';
 p.task_layer_inspect=options[3]=='1';p.task_record_timelapse=options[4]=='1';p.auto_offset_cali=options[5]=='1'?1:0;
 auto print=(int(*)(void*,BBL::PrintParams,BBL::OnUpdateStatusFn,BBL::WasCancelledFn,BBL::OnWaitFn))symbol("bambu_network_start_print");
 // Studio runs the transfer off its UI thread. Keep servicing the module's
 // queued main-thread callbacks while upload/notification delivery is pending.
 // The control pipe belongs to this exact bridge process and immutable GO token.
 // No path, command, printer ID or arbitrary vendor message is accepted here.
 std::atomic<bool> cancelRequested(false),cancelObserved(false);
 std::thread control([&]{
  std::string line;bool discard=false;char c;
  while(std::cin.get(c)){
   if(c=='\n'){
    if(!discard&&line=="CANCEL "+dispatchToken)cancelRequested=true;
    line.clear();discard=false;
   }else if(!discard){
    if(line.size()>=80){line.clear();discard=true;}else line+=c;
   }
  }
 });
 control.detach(); // Process exits with _Exit; stdin remains private until then.
 std::mutex outputMutex;std::atomic<bool> transferDone(false);int result=-1;
 std::thread transfer([&]{
  try{
   result=print(agent,p,[&](int stage,int code,std::string){
    // Never expose vendor descriptions: they can contain signed URLs.
    std::lock_guard<std::mutex> lock(outputMutex);std::cout<<"DW_STAGE "<<stage<<" "<<code<<std::endl;
   },[&]{
    if(!cancelRequested)return false;
    if(!cancelObserved.exchange(true)){std::lock_guard<std::mutex> lock(outputMutex);std::cout<<"DW_CANCEL_OBSERVED"<<std::endl;}
    return true;
   },[](int,std::string){
    // Match Studio's non-cancelling wait callback. This only completes the
    // transfer handshake; exact-job telemetry remains the start authority.
    return true;
   });
  }catch(...){result=-1;}
  transferDone=true;
 });
 while(!transferDone)pump();
 transfer.join();
 std::cout<<"DW_RESULT "<<result<<std::endl;
 for(int i=0;i<100;i++)pump();
 // The module owns background threads; avoid destructor races at process exit.
 std::_Exit(result==0?0:12);
}
