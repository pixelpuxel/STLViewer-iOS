// Offline ABI fixture: no network, file upload, device access or real printing.
#include "../VendorABI/bambu_networking.hpp"
#include <atomic>
#include <chrono>
#include <thread>
#include <memory>
#include <cstdlib>
static std::function<void(std::function<void()>)> queueMain;
static std::function<void(std::string,std::string)> message;
extern "C" {
void* bambu_network_create_agent(std::string){return reinterpret_cast<void*>(1);}
int bambu_network_set_config_dir(void*,std::string){return 0;}
int bambu_network_set_country_code(void*,std::string){return 0;}
int bambu_network_set_get_country_code_fn(void*,std::function<std::string()>){return 0;}
int bambu_network_set_cert_file(void*,std::string,std::string){return 0;}
int bambu_network_set_extra_http_header(void*,std::map<std::string,std::string>){return 0;}
int bambu_network_set_queue_on_main_fn(void*,std::function<void(std::function<void()>)> fn){queueMain=fn;return 0;}
int bambu_network_start(void*){return 0;}
bool bambu_network_start_discovery(void*,bool,bool){return false;}
int bambu_network_change_user(void*,std::string){return 0;}
int bambu_network_update_cert(void*){return 0;}
int bambu_network_get_user_print_info(void*,unsigned* http,std::string*){*http=200;return 0;}
bool bambu_network_is_server_connected(void*){return true;}
int bambu_network_connect_server(void*){return 0;}
int bambu_network_set_on_message_fn(void*,std::function<void(std::string,std::string)> fn){message=fn;return 0;}
int bambu_network_start_subscribe(void*,std::string){return 0;}
int bambu_network_set_user_selected_machine(void*,std::string){return 0;}
void bambu_network_install_device_cert(void*,std::string,bool){}
int bambu_network_send_message(void*,std::string device,std::string body,int,int){
 if(body.find("get_auto_nozzle_mapping")!=std::string::npos){
  const auto key=body.find("\"sequence_id\":\"");if(key==std::string::npos)return -1;
  const auto start=key+15,end=body.find('"',start);const auto sequence=body.substr(start,end-start);
  message(device,"{\"print\":{\"command\":\"get_auto_nozzle_mapping\",\"sequence_id\":\""+sequence+"\",\"result\":\"success\",\"errno\":0,\"mapping\":[-1,1,17]}}");
 }else message(device,"{\"gcode_state\":\"FAILED\",\"print_error\":0}");return 0;
}
int bambu_network_start_print(void*,BBL::PrintParams params,BBL::OnUpdateStatusFn update,BBL::WasCancelledFn cancel,BBL::OnWaitFn wait){
 if(params.filename!="fixture.3mf"||params.config_filename!="config.3mf")return -9003;
 if(params.task_bed_type!="hot_plate"&&params.task_bed_type!="textured_plate"&&params.task_bed_type!="supertack_plate")return -9004;
 if(params.nozzles_info!="[]")return -9005;
 if(!params.nozzle_mapping.empty()&&params.nozzle_mapping!="[1,19,16,-1]")return -9006;
 auto pumped=std::make_shared<std::atomic<bool>>(false);
 queueMain([pumped]{*pumped=true;});
 for(int i=0;i<200&&!*pumped;i++)std::this_thread::sleep_for(std::chrono::milliseconds(10));
 if(!*pumped)return -9001;
 const auto mode=params.task_name=="FakeCancelUpload" ? "upload":std::getenv("DW_FAKE_TRANSFER_MODE");
 if(mode&&(std::string(mode)=="upload"||std::string(mode)=="after-command")){
  update(1,25,"private upload metadata");
  if(std::string(mode)=="after-command")update(3,100,"private command metadata");
  for(int i=0;i<200;i++){
   if(cancel()){update(7,-18,"private canceled metadata");return -18;}
   std::this_thread::sleep_for(std::chrono::milliseconds(10));
  }
  update(6,100,"private finished metadata");return 0;
 }
 if(cancel()||!wait(5,"private fixture metadata"))return -9002;
 update(1,50,"must not escape: https://private.invalid/token");
 return 0;
}
}
