extends XRController3D

#region var

const ALCANCE_MAO := 0.25
const COOLDOWN_MS := 800
const DESTINOS := {
	"Button2": Vector3(-25.5, 0.0, -7.5),
	"Button3": Vector3(-26.4, 0.0, -3.2),
}
const MOSTRAR_SE_ESCONDIDO := ["Button2", "Button3", "btn_barriga", "btn_doppler"]
const ALCANCE_ESPECIAL := {"Button2": 0.25, "Button3": 0.20}
const GRACA_MS := 250

var _foco_box: MeshInstance3D
var _foco_borda: MeshInstance3D
var _borda_pc := false

var _destacado: Node3D = null
var _alvo_recente = null
var _alvo_recente_ms := 0
var _b2_log_ms := 0
var _interativos: Array[Interactable] = []
var _ultimo_uso := {}
var _spawn := Vector3.ZERO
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
	if is_instance_valid(sala):
		_coletar_interativos(sala)
	else:
		_coletar_interativos(get_tree().current_scene)
	
	_configurar_foco_visual()
	
	if is_instance_valid(button_2):
		print("[b2] layer=", button_2.collision_layer, " escala mundo=", button_2.global_transform.basis.get_scale(), " pos=", button_2.global_position)

	var origem: XROrigin3D = get_parent()
	_spawn = origem.global_position
	if origem.has_signal("xr_started"):
		origem.connect("xr_started", _ao_iniciar_xr)
	else:
		_ao_iniciar_xr()
	pass;

func _physics_process(_delta: float) -> void:
	var alvo_raio = null
	if $RayCast3D.is_colliding():
		var c = $RayCast3D.get_collider()
		if c and c.has_method("teleport_player"):
			lastRCButton = c
		alvo_raio = c

	var perto := _interativo_mais_perto()
	var novo = perto if perto != null else alvo_raio
	if novo != null:
		_alvo_recente = novo
		_alvo_recente_ms = Time.get_ticks_msec()

	if novo != activePointedObject:
		activePointedObject = novo
		_destacar(novo)
		if novo != null:
			trigger_haptic_pulse("haptic", 0.0, 0.3, 0.05, 0.0)
			print("[alvo] ", novo.name, " (", "mão" if perto != null else "raio", ")")

	_log_botao2(alvo_raio, novo)

func _on_button_pressed(name: String) -> void:
	if name == "ax_button": # botão A: calibra a altura
		var o: XROrigin3D = get_parent()
		o.world_scale = 1.0 if o.world_scale >= 1.7 else o.world_scale + 0.15
		await get_tree().process_frame
		await get_tree().process_frame
		var cam: XRCamera3D = $"../XRCamera3D"
		print("[altura] world_scale=", o.world_scale, " olhos=", cam.global_position.y - o.global_position.y, " origem_y=", o.global_position.y)
		return
	
	if name == "by_button": # botão B: volta ao spawn
		_colocar_cabeca_em(_spawn)
		return
	
	if name != "grip_click":
		return

	var alvo = activePointedObject
	if alvo == null and is_instance_valid(_alvo_recente) and Time.get_ticks_msec() - _alvo_recente_ms < GRACA_MS:
		alvo = _alvo_recente
		print("[grip] usando alvo recente: ", alvo.name)
	if alvo == null:
		print("[grip] alvo: NADA")
		return
	
	var dist_texto := ""
	if $RayCast3D.is_colliding() and $RayCast3D.get_collider() == alvo:
		dist_texto = " dist=" + str(global_position.distance_to($RayCast3D.get_collision_point()))
	elif alvo is Node3D:
		dist_texto = " dist_mao=" + str(_ponto_mao().distance_to(alvo.global_position))

	print("[grip] alvo: ", alvo.name, dist_texto)
	
	var agora := Time.get_ticks_msec()
	if agora - _ultimo_uso.get(alvo, -100000) < COOLDOWN_MS:
		print("[grip] ignorado (cooldown): ", alvo.name)
		return
	_ultimo_uso[alvo] = agora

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

func _ao_iniciar_xr() -> void:
	await get_tree().create_timer(0.5).timeout
	if not is_inside_tree():
		return
	_colocar_cabeca_em(_spawn)

func _teleportar(botao: Interactable) -> void:
	var destino: Vector3
	if DESTINOS.has(String(botao.name)):
		destino = DESTINOS[String(botao.name)]
	elif is_instance_valid(botao.local_to_teleport):
		destino = botao.local_to_teleport.global_position
	else:
		print("[tp] sem destino: ", botao.name)
		return
	_colocar_cabeca_em(destino)

func _colocar_cabeca_em(destino: Vector3) -> void:
	var origem: XROrigin3D = get_parent()
	var cam: XRCamera3D = $"../XRCamera3D"
	destino.y = _chao_em(destino)
	var desvio := cam.global_position - origem.global_position
	desvio.y = 0.0
	origem.global_position = destino - desvio
	var corpo := get_node_or_null("../PlayerBody")
	if corpo and "velocity" in corpo:
		corpo.velocity = Vector3.ZERO
	print("[tp] destino=", destino, " desvio da cabeça=", desvio)
	_conferir_posicao(destino)

func _chao_em(p: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 2.0, p + Vector3.DOWN * 3.0)
	q.collision_mask = 1
	var r := get_world_3d().direct_space_state.intersect_ray(q)
	return r["position"].y if not r.is_empty() else p.y

func _conferir_posicao(destino: Vector3) -> void:
	for i in 3:
		await get_tree().physics_frame
		if not is_inside_tree():
			return
	var erro: Vector3 = $"../XRCamera3D".global_position - destino
	erro.y = 0.0
	print("[tp] erro depois: ", erro.length(), " m", "  <-- ALTO: parede/colisão?" if erro.length() > 0.25 else "")

func _coletar_interativos(no: Node) -> void:
	for filho in no.get_children():
		if filho is Interactable:
			_interativos.append(filho)
		_coletar_interativos(filho)

func _ponto_mao() -> Vector3:
	return global_position + (-global_transform.basis.z).normalized() * 0.05

func _distancia_ate(b: Interactable) -> float:
	var mao_pos := _ponto_mao()
	var local := b.to_local(mao_pos)
	var na_caixa := local.clamp(Vector3(-0.5, -0.5, -0.5), Vector3(0.5, 0.5, 0.5))
	return mao_pos.distance_to(b.to_global(na_caixa))

func _interativo_mais_perto() -> Interactable:
	if _modo_pc:
		return null
	var melhor: Interactable = null
	var menor_folga := 0.0
	for b in _interativos:
		if not is_instance_valid(b):
			continue
		var folga : float = _distancia_ate(b) - ALCANCE_ESPECIAL.get(String(b.name), ALCANCE_MAO)
		if folga < menor_folga:
			menor_folga = folga
			melhor = b
	return melhor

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

func _destacar(alvo) -> void:
	_remover_destaque()
	if not (alvo is Interactable) or not is_instance_valid(_foco_box):
		return
	_destacado = alvo
	var n: Node3D = alvo
	var xf := Transform3D(Basis.IDENTITY, n.global_position)
	var s := n.global_transform.basis.get_scale().abs()
	var escala := Vector3(maxf(s.x, 0.06), maxf(s.y, 0.06), maxf(s.z, 0.06))
	_foco_box.global_transform = xf
	_foco_box.scale = escala
	_foco_box.visible = true
	if is_instance_valid(_foco_borda):
		_foco_borda.global_transform = xf
		_foco_borda.scale = escala
		_foco_borda.visible = true

func _remover_destaque() -> void:
	if is_instance_valid(_foco_box):
		_foco_box.visible = false
	if is_instance_valid(_foco_borda):
		_foco_borda.visible = false
	_destacado = null

func _configurar_foco_visual() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = true
	mat.albedo_color = Color(0.1, 0.95, 1.0, 0.06)

	var box := BoxMesh.new()
	box.size = Vector3.ONE
	box.material = mat

	_foco_box = MeshInstance3D.new()
	_foco_box.name = "FocoMira"
	_foco_box.top_level = true
	_foco_box.visible = false
	_foco_box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_foco_box.mesh = box
	add_child(_foco_box)
	var mat_borda := StandardMaterial3D.new()
	mat_borda.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat_borda.no_depth_test = true
	mat_borda.albedo_color = Color(0.1, 0.95, 1.0, 0.95)

	var imm := ImmediateMesh.new()
	var h := 0.5
	var pts := [
		Vector3(-h, -h, -h), Vector3(h, -h, -h), Vector3(h, h, -h), Vector3(-h, h, -h),
		Vector3(-h, -h, h),  Vector3(h, -h, h),  Vector3(h, h, h),  Vector3(-h, h, h),
	]
	var arestas := [
		[0, 1], [1, 2], [2, 3], [3, 0],
		[4, 5], [5, 6], [6, 7], [7, 4],
		[0, 4], [1, 5], [2, 6], [3, 7],
	]
	imm.surface_begin(Mesh.PRIMITIVE_LINES)
	for e in arestas:
		imm.surface_add_vertex(pts[e[0]])
		imm.surface_add_vertex(pts[e[1]])
	imm.surface_end()

	_foco_borda = MeshInstance3D.new()
	_foco_borda.name = "FocoBorda"
	_foco_borda.top_level = true
	_foco_borda.visible = false
	_foco_borda.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_foco_borda.mesh = imm
	_foco_borda.material_override = mat_borda
	add_child(_foco_borda)

func _malhas_de(no: Node) -> Array[MeshInstance3D]:
	var r: Array[MeshInstance3D] = []
	for f in no.get_children():
		if f is MeshInstance3D:
			r.append(f)
		r.append_array(_malhas_de(f))
	return r

func _log_botao2(alvo_raio, ativo) -> void:
	if _modo_pc or not is_instance_valid(button_2) or Time.get_ticks_msec() - _b2_log_ms < 400:
		return
	var d := _distancia_ate(button_2)
	if d > 0.6:
		return
	_b2_log_ms = Time.get_ticks_msec()
	print("[b2] mão=", snappedf(d, 0.01), " raio=", alvo_raio.name if alvo_raio != null else "NADA", " ativo=", ativo.name if ativo != null else "NADA")

func _exit_tree() -> void:
	_remover_destaque()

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
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and k.keycode == KEY_H:
			_alternar_borda_pc()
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

func _alternar_borda_pc() -> void:
	_borda_pc = not _borda_pc
	if not _borda_pc:
		_remover_destaque()
		print("[borda] desligada")
		return
	var r := _mirar()
	if r.is_empty():
		_borda_pc = false
		print("[borda] nada na mira")
		return
	var alvo = r["collider"]
	_destacar(alvo)
	if alvo is Interactable:
		print("[borda] ligada em ", alvo.name, " layer=", alvo.collision_layer)
	else:
		print("[borda] ", alvo.name, " não é Interactable, sem borda")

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
