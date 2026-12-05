#include "ViewerSliceBridge.h"
#include "libslic3r/pchheader.hpp"
#include "libslic3r/Model.hpp"
#include "libslic3r/Print.hpp"
#include "libslic3r/Preset.hpp"
#include "libslic3r/Utils.hpp"
#include "libslic3r/Format/bbs_3mf.hpp"
#include <nlohmann/json.hpp>
#include <tbb/global_control.h>
#include <tbb/task_arena.h>
#include <atomic>
#include <mutex>
#include <filesystem>
#include <set>
using namespace Slic3r;
using json=nlohmann::json;
namespace { std::mutex engineMutex; }
struct SVSliceJob {
    std::atomic<float> progress{0};
    std::atomic<int> phase{0};
    std::atomic<bool> cancelled{false};
    Print print;
    std::string result,error;
};
namespace {
struct ImportResources {
    PlateDataPtrs plates;
    std::vector<Preset*> presets;
    ~ImportResources() {for(auto *p:plates)delete p;for(auto *p:presets)delete p;}
};
void check(SVSliceJob *job) {if(job->cancelled)throw CanceledException();}
bool isMeshSource(const char *path) {return boost::algorithm::iends_with(path,".stl");}
Model loadProject(SVSliceJob *job,const char *path,DynamicPrintConfig& config,ImportResources& resources) {
    if(!path || !std::filesystem::is_regular_file(path) || std::filesystem::file_size(path)>256*1024*1024)
        throw std::runtime_error("Bitte eine lokale Modelldatei unter 256 MB auswählen.");
    check(job);
    ConfigSubstitutionContext substitutions(ForwardCompatibilitySubstitutionRule::EnableSilent);
    En3mfType type=En3mfType::From_Other;Semver version;
    auto model=isMeshSource(path) ? Model::read_from_file(path) : Model::read_from_archive(path,&config,&substitutions,type,
        LoadStrategy::AddDefaultInstances|LoadStrategy::LoadModel|LoadStrategy::LoadConfig|LoadStrategy::CheckVersion,
        &resources.plates,&resources.presets,&version,[job](int,int,int,bool& cancel){cancel=job->cancelled;});
    check(job);
    if(model.objects.empty())throw std::runtime_error("Die 3MF enthält keine Modellgeometrie zum erneuten Slicen. Reiner G-Code lässt sich nicht zurück in das ursprüngliche Modell umwandeln.");
    size_t triangles=0;
    for(auto *object:model.objects)for(auto *volume:object->volumes) {
        triangles+=volume->mesh().its.indices.size();
        if(triangles>1000000)throw std::runtime_error("Für das lokale Slicen bitte ein Projekt mit höchstens einer Million Dreiecken verwenden.");
    }
    return model;
}
std::string value(const DynamicPrintConfig& config,const char *key) {auto* p=config.option(key);return p?p->serialize():"";}
bool hasProfile(const DynamicPrintConfig& config) {
    return !value(config,"printer_model").empty() && !value(config,"machine_start_gcode").empty();
}
void applyProfile(DynamicPrintConfig& config,const char *profile) {
    ConfigSubstitutionContext substitutions(ForwardCompatibilitySubstitutionRule::EnableSilent);
    std::map<std::string,std::string> attributes;std::string reason;
    if(config.load_from_json(profile,substitutions,false,attributes,reason)!=0)
        throw std::runtime_error("Das gewählte Druckprofil konnte nicht geladen werden: "+reason);
}
std::string displayValue(const ConfigOption& option,const ConfigOptionDef& definition) {
    if(definition.type==coString)return static_cast<const ConfigOptionString&>(option).value;
    // Some upstream vector defaults deliberately have no per-instance enum map.
    // Serialize a copy using the authoritative definition instead of dereferencing it.
    if(definition.type==coEnums) {
        const auto& values=static_cast<const ConfigOptionInts&>(option).values;
        if(!definition.enum_keys_map) {ConfigOptionInts copy(values);return copy.serialize();}
        if(definition.nullable) {ConfigOptionEnumsGenericNullable copy(definition.enum_keys_map);copy.values=values;return copy.serialize();}
        ConfigOptionEnumsGeneric copy(definition.enum_keys_map);copy.values=values;return copy.serialize();
    }
    return option.serialize();
}
void applyOverrides(DynamicPrintConfig& config,const char *encoded) {
    if(!encoded || !*encoded)return;
    auto overrides=json::parse(encoded);
    if(!overrides.is_object())throw std::runtime_error("Ungültige Slicer-Einstellungen.");
    for(auto it=overrides.begin();it!=overrides.end();++it) {
        auto *definition=print_config_def.get(it.key());
        if(!definition || definition->readonly || it.key()=="post_process" || definition->printer_technology==ptSLA || !it.value().is_string())
            throw std::runtime_error("Diese Einstellung ist auf iOS nicht änderbar: "+it.key());
        auto text=it.value().get<std::string>();
        if(definition->type==coString)config.set_key_value(it.key(),new ConfigOptionString(text));
        else if(definition->type==coEnums) {
            std::unique_ptr<ConfigOption> option(definition->create_empty_option());
            if(!option->deserialize(text,false))throw std::runtime_error("Ungültiger Wert für "+it.key());
            config.set_key_value(it.key(),option.release());
        }
        else config.set_deserialize_strict(it.key(),text);
    }
    auto errors=config.validate();
    if(!errors.empty())throw std::runtime_error("Slicer-Einstellung prüfen: "+errors.begin()->first+" – "+errors.begin()->second);
}
// Same nozzle inventory initialization as the desktop preset defaults (including hotend racks).
void initializeInventory(DynamicPrintConfig& config,bool preserveInventory) {
    const size_t count=config.option<ConfigOptionFloats>("filament_diameter")->values.size();
    config.set_num_filaments(count);
    for(const char *key:{"filament_map","filament_map_2","filament_volume_map","filament_nozzle_map"}) {
        auto *map=config.option<ConfigOptionInts>(key,true);
        if(map->values.size()!=count)map->values.resize(count,map->values.empty()?1:map->values.front());
    }
    auto diameters=config.option<ConfigOptionFloats>("nozzle_diameter")->values;
    auto maximum=config.option<ConfigOptionInts>("extruder_max_nozzle_count")->values;
    // Keep an explicitly stored project inventory; synthesize only absent defaults.
    auto *stored=config.option<ConfigOptionInts>("extruder_nozzle_count",true);
    if(preserveInventory && stored->values.size()==diameters.size() && std::all_of(stored->values.begin(),stored->values.end(),[](int n){return n>0;}))return;
    std::vector<int> counts,slots,types;std::vector<double> nozzleDiameters;int id=0;
    for(size_t e=0;e<diameters.size();++e) {
        int n=e<maximum.size()?std::max(1,maximum[e]):1;counts.push_back(n);
        for(int s=0;s<n;++s) {slots.push_back(id++);nozzleDiameters.push_back(diameters[e]);types.push_back(int(get_default_nozzle_volume_type(config,int(e),s)));}
    }
    stored->values=counts;
    config.option<ConfigOptionInts>("extruder_nozzle_slot",true)->values=slots;
    config.option<ConfigOptionFloats>("extruder_nozzle_diameter",true)->values=nozzleDiameters;
    config.option<ConfigOptionEnumsGeneric>("extruder_nozzle_volume_type",true)->values=types;
}
int failure(SVSliceJob *job) {
    try {throw;}catch(const CanceledException&) {job->error="Slicen abgebrochen.";return 2;}
    catch(const std::exception& e){job->error=e.what();return 1;}
    catch(...){job->error="Der lokale Slicer wurde mit einem unbekannten Fehler beendet.";return 1;}
}
}
const char *sv_slice_engine_version() {return "Bambu Studio 23a33758933e · STL Viewer iOS";}
SVSliceJob *sv_slice_create() {try {return new SVSliceJob;}catch(...){return nullptr;}}
void sv_slice_destroy(SVSliceJob *job) {delete job;}
void sv_slice_cancel(SVSliceJob *job) {if(job){job->cancelled=true;job->print.cancel();}}
float sv_slice_progress(const SVSliceJob *job) {return job?job->progress.load():0;}
int sv_slice_phase(const SVSliceJob *job) {return job?job->phase.load():0;}
const char *sv_slice_result(const SVSliceJob *job) {return job?job->result.c_str():"";}
const char *sv_slice_error(const SVSliceJob *job) {return job?job->error.c_str():"Der Slicer konnte nicht gestartet werden.";}
int sv_slice_inspect(SVSliceJob *job,const char *source,const char *temporary) {
    if(!job)return 1;
    try {
        std::lock_guard<std::mutex> lock(engineMutex);
        set_temporary_dir(temporary);set_logging_level(1);
        DynamicPrintConfig config;ImportResources resources;
        auto model=loadProject(job,source,config,resources);
        json plates=json::array();
        for(size_t i=0;i<resources.plates.size();++i) {
            auto *p=resources.plates[i];plates.push_back({{"index",i},{"name",p->plate_name.empty()?"Druckplatte "+std::to_string(i+1):p->plate_name}});
        }
        if(plates.empty())plates.push_back({{"index",0},{"name","Druckplatte 1"}});
        job->result=json({{"hasProfile",hasProfile(config)},{"printer",value(config,"printer_model")},
            {"nozzle",value(config,"nozzle_diameter")},{"material",value(config,"filament_type")},{"bedType",value(config,"curr_bed_type")},
            {"plates",plates},{"engine",sv_slice_engine_version()}}).dump();
        return 0;
    } catch(...) {return failure(job);}
}
int sv_slice_configuration(SVSliceJob *job,const char *source,const char *profile,int plateIndex,const char *temporary) {
    if(!job)return 1;
    try {
        std::lock_guard<std::mutex> lock(engineMutex);
        set_temporary_dir(temporary);set_logging_level(1);check(job);
        DynamicPrintConfig config;config.apply(FullPrintConfig::defaults());
        ImportResources resources;DynamicPrintConfig project;
        if(source && *source) {auto model=loadProject(job,source,project,resources);config.apply(project);}
        if(profile && *profile) {config.clear();config.apply(FullPrintConfig::defaults());applyProfile(config,profile);}
        if(plateIndex>=0 && plateIndex<int(resources.plates.size()))config.apply(resources.plates[plateIndex]->config);
        json options=json::array();
        for(const auto& [key,definition]:print_config_def.options) {
            if(definition.printer_technology==ptSLA || definition.type==coNone)continue;
            const auto *option=config.option(key);
            if(!option)option=definition.default_value.get();
            if(!option)continue;
            options.push_back({{"key",key},{"label",definition.full_label.empty()?definition.label:definition.full_label},
                {"category",definition.category},{"help",definition.tooltip},{"unit",definition.sidetext},
                {"type",int(definition.type)},{"value",displayValue(*option,definition)},
                {"editable",!definition.readonly && key!="post_process" && key!="printer_technology" && (definition.type!=coEnums || definition.enum_keys_map)},{"choices",definition.enum_values},
                {"choiceLabels",definition.enum_labels},{"minimum",definition.min},{"maximum",definition.max},
                {"multiline",definition.multiline}});
        }
        job->result=options.dump();return 0;
    }catch(...) {return failure(job);}
}
int sv_slice_run(SVSliceJob *job,const char *source,const char *profile,int plateIndex,const char *output,const char *temporary,const char *bedType,const char *overrides) {
    if(!job)return 1;
    std::string staging;
    try {
        std::lock_guard<std::mutex> lock(engineMutex);
        check(job);set_temporary_dir(temporary);set_logging_level(1);job->phase=0;
        ImportResources resources;DynamicPrintConfig project;
        auto model=loadProject(job,source,project,resources);
        const int plateCount=std::max(1,int(resources.plates.size()));
        if(plateIndex<0 || plateIndex>=plateCount)throw std::runtime_error("Die ausgewählte Druckplatte ist nicht vorhanden.");
        DynamicPrintConfig config;config.apply(FullPrintConfig::defaults());
        if(profile && *profile) {
            applyProfile(config,profile);
        } else {
            if(!hasProfile(project))throw std::runtime_error("Das Modell enthält kein vollständiges Druckprofil. Bitte Drucker und Material auswählen.");
            config.apply(project);
        }
        if(!resources.plates.empty())config.apply(resources.plates[plateIndex]->config);
        applyOverrides(config,overrides);
        if(auto *scripts=config.option<ConfigOptionStrings>("post_process");scripts && !scripts->values.empty())
            throw std::runtime_error("Das Projekt enthält externe Nachbearbeitungsskripte. Diese können auf iOS nicht ausgeführt werden. Bitte vor dem Slicen im Projekt entfernen.");
        if(bedType && *bedType)config.set_deserialize_strict("curr_bed_type",bedType);
        else if(profile && *profile && project.option("curr_bed_type"))
            config.set_key_value("curr_bed_type",project.option("curr_bed_type")->clone());
        initializeInventory(config,!(profile && *profile) && project.has("extruder_nozzle_count") && project.has("extruder_nozzle_slot") && project.has("extruder_nozzle_diameter") && project.has("extruder_nozzle_volume_type"));config.normalize_fdm();job->phase=1;check(job);
        if(!resources.plates.empty()) {
            const auto& membership=resources.plates[plateIndex]->objects_and_instances;
            if(membership.empty())throw std::runtime_error("Die ausgewählte Druckplatte enthält keine druckbaren Modellinstanzen.");
            std::set<std::pair<int,int>> selected(membership.begin(),membership.end());
            for(size_t o=0;o<model.objects.size();++o)for(size_t i=0;i<model.objects[o]->instances.size();++i) {
                auto *instance=model.objects[o]->instances[i];instance->printable=instance->printable && selected.count({int(o),int(i)});
            }
        }
        // Bambu's desktop plate layout: ceil(sqrt(count)) columns, one-fifth bed gap.
        auto area=config.option<ConfigOptionPoints>("printable_area")->values;
        if(area.size()<3)throw std::runtime_error("Das Druckprofil enthält keine gültige Druckfläche.");
        BoundingBoxf bed(area);int columns=int(std::ceil(std::sqrt(double(plateCount))));
        if(isMeshSource(source)) {
            model.center_instances_around_point(bed.center());
            for(auto *object:model.objects)object->ensure_on_bed();
            auto size=model.bounding_box().size();
            if(size.x()>bed.size().x() || size.y()>bed.size().y() || size.z()>config.option<ConfigOptionFloat>("printable_height")->value)
                throw std::runtime_error("Das Modell passt in dieser Größe nicht in den gewählten Drucker. Bitte ein passendes Druckprofil oder ein kleineres Modell wählen.");
        }
        Vec3d origin((plateIndex%columns)*bed.size().x()*1.2,-(plateIndex/columns)*bed.size().y()*1.2,0);
        model.curr_plate_index=plateIndex;
        job->print.set_plate_index(plateIndex);job->print.set_plate_origin(origin);
        job->print.set_status_callback([job](const PrintBase::SlicingStatus& s){check(job);if(s.percent>=0)job->progress=std::clamp(s.percent/100.f,0.f,.97f);});
        job->print.apply(model,config);check(job);
        auto problem=job->print.validate();if(!problem.string.empty())throw std::runtime_error(problem.string);
        staging=std::string(output)+".partial.gcode";job->phase=2;
        tbb::global_control threads(tbb::global_control::max_allowed_parallelism,2);
        tbb::task_arena arena(2);GCodeProcessorResult result;
        arena.execute([&]{job->print.process();check(job);job->phase=3;job->print.export_gcode(staging,&result);});
        check(job);
        if(std::rename(staging.c_str(),output)!=0)throw std::runtime_error("Die geslicte Datei konnte nicht gespeichert werden.");
        job->result=json({{"path",output},{"engine",sv_slice_engine_version()},{"plate",plateIndex},
            {"printer",value(config,"printer_model")},{"nozzle",value(config,"nozzle_diameter")}}).dump();
        job->progress=1;job->phase=4;return 0;
    } catch(...) {if(!staging.empty())std::remove(staging.c_str());return failure(job);}
}
