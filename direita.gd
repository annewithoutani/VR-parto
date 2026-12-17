extends XRController3D

#region var

var activePointedObject = null
var lastRCButton : StaticBody3D
var birth_started := false
var clipboard_instruction_started := false
var segurando_doppler := false
# ----------------------- DEBUG -----------------------
var _modo_pc := false
var _debug_control: Control
var _pranch_local := Transform3D.IDENTITY
var _pranch_offset := Vector3(0.14, -0.30, -0.5)
# --------------------- FIM DEBUG ---------------------

@onready var bebe: Node3D = $"../../Start/bebe"
@onready var button_2: Interactable = $"../../Start/Button2"
@onready var button_3: Interactable = $"../../Start/Button3"
@onready var button_prancheta_mesa: Interactable = $"../../Start/Button"
@onready var btn_prancheta: Interactable = $"../../Start/btn_prancheta"
@onready var btn_barriga: Interactable = $"../../Start/mulher1/btn_barriga"
@onready var btn_doppler: Interactable = $"../../Start/mesa1/Sonar/btn_doppler"
@onready var pranch: Node3D = $RightHand/PRANCH
@onready var prancheta: Node3D = $"../../Start/prancheta"
@onready var doppler_mesa: Node3D = $"../../Start/mesa1/Sonar/Doppler"
@onready var doppler_mao: Node3D = $RightHand/DOPPLER

@onready var aud_3: AudioStreamPlayer = $"../../Start/aud3"
@onready var mulher: AudioStreamPlayer3D = $"../../Start/AudioStreamPlayer3D3"

@onready var enfermeira: Sprite3D = $"../XRCamera3D/enfermeira"
@onready var relogio: Sprite3D = $"../XRCamera3D/relogio"
@onready var roupa: Sprite3D = $"../XRCamera3D/roupa"
@onready var color: Sprite3D = $"../XRCamera3D/color"
@onready var adorno: Sprite3D = $"../XRCamera3D/adorno"

@onready var mao: Area3D = $grab_collision
@onready var mae: Area3D = $"../../Start/Area3D"
@onready var batimento: AudioStreamPlayer3D = $"../../Start/batimento"
@onready var sala: Node3D = $"../../Start"

#endregion

func _ready() -> void:
	adorno.modulate.a = 0
	enfermeira.modulate.a = 0
	relogio.modulate.a = 0
	roupa.modulate.a = 0
	bebe.hide();
	doppler_mao.hide()
	# ----------------------- DEBUG -----------------------
	doppler_mao.transform = Transform3D.IDENTITY
	$RightHand/DOPPLER/Doppler.position = Vector3(0, 0, -0.08)

	# Raio: não pega Areas, alcança 2,5 m e fica visível
	$RayCast3D.collide_with_areas = false
	$RayCast3D.target_position = Vector3(0, 0, -2.5)
	var laser := MeshInstance3D.new()
	var caixa := BoxMesh.new()
	caixa.size = Vector3(0.004, 0.004, 2.5)
	laser.mesh = caixa
	laser.position.z = -1.25
	$RayCast3D.add_child(laser)
	
	_modo_pc = OS.is_debug_build() and OS.get_name() != "Android"
	if _modo_pc:
		var canvas = CanvasLayer.new()
		add_child(canvas) # Cria uma camada 2D por cima do mundo 3D
		
		_debug_control = Control.new()
		canvas.add_child(_debug_control)
		_debug_control.set_anchors_preset(Control.PRESET_FULL_RECT) # Faz ocupar a tela toda
		
		# Conecta o sinal nativo de desenho do Control à nossa função
		_debug_control.connect("draw", Callable(self, "_desenhar_mira"))
		_pranch_local = pranch.transform
		pranch.top_level = true
		doppler_mao.top_level = true
	# --------------------- FIM DEBUG ---------------------
	#connect("grip_click", btnPressedOnRightCntrler);
	pass;

func _physics_process(_delta: float) -> void:
	if $RayCast3D.is_colliding():
		var c = $RayCast3D.get_collider();
		if c.has_method("teleport_player"):
			lastRCButton = c
		activePointedObject = c
	else:
		activePointedObject = null

func _on_button_pressed(name: String) -> void:
	if name == "ax_button": # botão A: calibra a altura
		var o: XROrigin3D = get_parent()
		o.world_scale = 1.0 if o.world_scale >= 1.7 else o.world_scale + 0.15
		await get_tree().process_frame
		await get_tree().process_frame
		var cam: XRCamera3D = $"../XRCamera3D"
		print("[altura] world_scale=", o.world_scale, " olhos=", cam.global_position.y - o.global_position.y, " origem_y=", o.global_position.y)
		return
	if name != "grip_click":
		return

	var alvo = activePointedObject
	if alvo == null:
		print("[grip] alvo: NADA")
		return
	print("[grip] alvo: ", alvo.name, " dist=", global_position.distance_to($RayCast3D.get_collision_point()))

	if sala.eh_preparo(String(alvo.name)):
		sala.clicar_preparo(String(alvo.name))
	elif alvo == btn_doppler:
		if not sala.preparo_ok:
			print("[doppler] bloqueado: conclua a sequência antes de pegar")
			return
		_toggle_doppler()
	elif alvo == btn_barriga:
		if segurando_doppler:
			sala.usar_doppler()
	elif alvo == button_prancheta_mesa or alvo == btn_prancheta:
		_toggle_clipboard()
	elif alvo == button_2 or alvo == button_3:
		_teleportar(alvo)
		prancheta.show()
		pranch.hide()
		if alvo == button_2:
			_start_birth_sequence()
		elif not clipboard_instruction_started:
			clipboard_instruction_started = true
			await get_tree().create_timer(1.0).timeout
			aud_3.play()

func _teleportar(botao: Interactable) -> void:
	if not is_instance_valid(botao.local_to_teleport):
		print("[tp] sem destino: ", botao.name)
		return
	var origem: XROrigin3D = get_parent()
	var cam: XRCamera3D = $"../XRCamera3D"
	var destino: Vector3 = botao.local_to_teleport.global_position
	var desvio := cam.global_position - origem.global_position
	desvio.y = 0.0
	print("[tp] destino=", destino, " desvio da cabeça=", desvio)
	origem.global_position = destino - desvio
	_conferir_teleporte(destino)

func _conferir_teleporte(destino: Vector3) -> void:
	for i in 3:
		await get_tree().physics_frame
	var erro: Vector3 = $"../XRCamera3D".global_position - destino
	erro.y = 0.0
	print("[tp] erro depois: ", erro.length(), " m")

func _toggle_doppler_debug() -> void:
	print("[doppler] visível=", doppler_mao.is_visible_in_tree(), " dist da mão=", global_position.distance_to($RightHand/DOPPLER/Doppler.global_position))

func _toggle_clipboard() -> void:
	if prancheta.is_visible_in_tree():
		pranch.show()
		prancheta.hide()
	else:
		prancheta.show()
		pranch.hide()
		

func _toggle_doppler() -> void:
	segurando_doppler = not segurando_doppler
	doppler_mesa.visible = not segurando_doppler
	doppler_mao.visible = segurando_doppler
	if segurando_doppler:
		# uma mão só: a prancheta volta para a mesa
		prancheta.show()
		pranch.hide()
	_toggle_doppler_debug()

func _start_birth_sequence() -> void:
	if birth_started:
		return
	birth_started = true
	sala.entrar_na_sala()

func _on_aud_1_finished() -> void:
	await get_tree().create_timer(7).timeout;
	var tween = create_tween();
	tween.tween_property(adorno, "modulate:a", 1.0, 1);
	tween.tween_property(relogio, "modulate:a", 1.0, 1);
	tween.tween_property(roupa, "modulate:a", 1.0, 1);
	tween.tween_property(enfermeira, "modulate:a", 1.0, 1);

func _on_aud_2_finished() -> void:
	
	var tween = create_tween();
	var tween1 = create_tween();
	var tween2 = create_tween();
	var tween3 = create_tween();
	var tween4 = create_tween();
	tween.tween_property(color, "modulate:a", 0.0, 1);
	tween1.tween_property(adorno, "modulate:a", 0.0, 1);
	tween2.tween_property(relogio, "modulate:a", 0.0, 1);
	tween3.tween_property(roupa, "modulate:a", 0.0, 1);
	tween4.tween_property(enfermeira, "modulate:a", 0.0, 1);
	#color.hide();

#var dist = global_position.distance_to(target.global_position)

# ----------------------- DEBUG -----------------------
const VELOCIDADE_TESTE := 3.0
const ALCANCE_TESTE := 6.0

func _process(delta: float) -> void:
	if not _modo_pc:
		return
	var cam: XRCamera3D = $"../XRCamera3D"

	# Prancheta "na mão": no PC não há controle, então ela fica à frente da câmera
	pranch.global_transform = cam.global_transform * Transform3D(Basis(), _pranch_offset) * _pranch_local
	doppler_mao.global_transform = cam.global_transform * Transform3D(Basis(), Vector3(0.14, -0.2, -0.45))
	
	if is_instance_valid(_debug_control):
		_debug_control.queue_redraw()

	var entrada := Input.get_vector("left", "right", "foward", "backward")
	if entrada == Vector2.ZERO:
		return
	var frente := -cam.global_transform.basis.z
	frente.y = 0.0
	frente = frente.normalized()
	var lado := cam.global_transform.basis.x
	lado.y = 0.0
	lado = lado.normalized()
	var origem: XROrigin3D = get_parent()
	origem.global_position += (lado * entrada.x + frente * -entrada.y) * VELOCIDADE_TESTE * delta
	
func _unhandled_input(event: InputEvent) -> void:
	if not _modo_pc:
		return
	if event is InputEventMouseButton and event.is_pressed():
		if event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			var passo := 0.05 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -0.05
			if event.shift_pressed:
				_pranch_offset.y += passo   # Shift + roda: sobe/desce
			else:
				_pranch_offset.z += passo   # roda: aproxima/afasta
			print("Offset da prancheta: ", _pranch_offset)
			return
		var alvo := _mirar()
		if alvo.is_empty():
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			var corpo = alvo["collider"]
			print("Mira em: ", corpo.name)
			if corpo is Interactable:
				activePointedObject = corpo
				lastRCButton = corpo as StaticBody3D
				_on_button_pressed("grip_click")
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			var origem: XROrigin3D = get_parent()
			origem.global_position = alvo["position"]

func _mirar() -> Dictionary:
	var cam: XRCamera3D = $"../XRCamera3D"
	var de := cam.global_position
	var ate := de - cam.global_transform.basis.z * ALCANCE_TESTE
	var consulta := PhysicsRayQueryParameters3D.create(de, ate)
	consulta.collision_mask = 1
	var corpo := get_node_or_null("../PlayerBody")
	if corpo is CollisionObject3D:
		consulta.exclude = [corpo.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(consulta)

func _desenhar_mira() -> void:
	if not is_instance_valid(_debug_control):
		return
		
	var centro := _debug_control.get_viewport_rect().size / 2.0
	
	# Usamos _debug_control.draw_line ao invés de tela.draw_line
	_debug_control.draw_line(centro + Vector2(-22, 0), centro + Vector2(22, 0), Color.LIGHT_CYAN, 4.0)
	_debug_control.draw_line(centro + Vector2(0, -22), centro + Vector2(0, 22), Color.LIGHT_CYAN, 4.0)

# --------------------- FIM DEBUG ---------------------

'''/*
func _on_area_3d_area_entered(area: Area3D) -> void:
	print(area.get_overlapping_bodies())
	pass # Replace with function body.
'''
