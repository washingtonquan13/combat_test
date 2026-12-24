#include "brixelizer_gi.h"
#include <gdextension_interface.h>
#include <godot_cpp/godot.hpp>
using namespace godot;
static void init(ModuleInitializationLevel l) {
	if (l == MODULE_INITIALIZATION_LEVEL_SCENE) GDREGISTER_CLASS(BrixelizerGI);
}
static void term(ModuleInitializationLevel) {}
extern "C" GDExtensionBool GDE_EXPORT brixelizer_library_init(GDExtensionInterfaceGetProcAddress a, const GDExtensionClassLibraryPtr l, GDExtensionInitialization *r) {
	GDExtensionBinding::InitObject o(a, l, r);
	o.register_initializer(init);
	o.register_terminator(term);
	o.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return o.init();
}
