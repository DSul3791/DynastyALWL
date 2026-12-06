extends RefCounted

# One Shader per distinct code for the whole run (QA #48, R-CORE-FIRST-TIME). Godot compiles each Shader object and builds its pipelines
# on its own, even when another one has the same code: every look made its own, so the welcome compiled them all again in one frame
# although the same shaders had been drawn while the client waited for the welcome (feature_warm.gd). Shaders are never changed after
# their code is set here, so sharing them is safe; each ShaderMaterial keeps its own parameters. Made on loader threads too: locked.

static var _shaders: Dictionary = {}   # code -> Shader
static var _lock: Mutex = Mutex.new()


static func shared(code: String) -> Shader:
	_lock.lock()
	var shader: Shader = _shaders.get(code)

	if shader == null:
		shader = Shader.new()
		shader.code = code
		_shaders[code] = shader

	_lock.unlock()
	return shader
