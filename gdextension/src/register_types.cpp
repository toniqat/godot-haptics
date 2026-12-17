#include "haptics_triggers.h"

#include <gdextension_interface.h>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

using namespace godot;

static HapticsTriggers *triggers = nullptr;

static void initialize_haptics_triggers(ModuleInitializationLevel p_level) {
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}
	GDREGISTER_CLASS(HapticsTriggers);
	triggers = memnew(HapticsTriggers);
	Engine::get_singleton()->register_singleton("HapticsTriggers", triggers);
}

static void uninitialize_haptics_triggers(ModuleInitializationLevel p_level) {
	if (p_level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}
	Engine::get_singleton()->unregister_singleton("HapticsTriggers");
	memdelete(triggers);
	triggers = nullptr;
}

extern "C" {
GDExtensionBool GDE_EXPORT haptics_triggers_library_init(GDExtensionInterfaceGetProcAddress p_get_proc_address, const GDExtensionClassLibraryPtr p_library, GDExtensionInitialization *r_initialization) {
	GDExtensionBinding::InitObject init_obj(p_get_proc_address, p_library, r_initialization);
	init_obj.register_initializer(initialize_haptics_triggers);
	init_obj.register_terminator(uninitialize_haptics_triggers);
	init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init_obj.init();
}
}
