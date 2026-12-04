class_name VehicleCatalog
extends RefCounted
## Lista central de veículos disponíveis. Na Fase 5 a garagem e a loja leem daqui.

const CONFIG_PATHS := [
	"res://resources/vehicles/onca_gt.tres",
	"res://resources/vehicles/tempestade_v12.tres",
	"res://resources/vehicles/serra_rx.tres",
]


static func load_all() -> Array[VehicleConfig]:
	var result: Array[VehicleConfig] = []
	for path: String in CONFIG_PATHS:
		var config := load(path) as VehicleConfig
		if config == null:
			push_warning("VehicleCatalog: não foi possível carregar %s" % path)
			continue
		result.append(config)
	return result
