extends SceneTree
## Arranca el servidor online, sin pantalla:
##   godot --headless --path . --script res://scripts/net/server_main.gd
## Puerto: variable de entorno PORT (la usan los servicios de hosting) o 9080.

func _initialize() -> void:
	var port := NetProtocol.DEFAULT_PORT
	var env_port := OS.get_environment("PORT")
	if env_port.is_valid_int():
		port = int(env_port)
	var server := GameServer.new()
	root.add_child(server)
	var err := server.start(port)
	if err != OK:
		printerr("No se pudo abrir el puerto %d: %s" % [port, error_string(err)])
		quit(1)
		return
	print("Servidor de Bazas escuchando en el puerto %d" % port)
