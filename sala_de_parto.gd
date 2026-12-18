extends Node3D

## Quantas vezes o som do coração toca seguidas (o arquivo dura uns 5 s).
@export var repeticoes_coracao := 2

@onready var timer_espera: Timer = get_node_or_null("TimerEspera")
@onready var timer_gemido: Timer = get_node_or_null("TimerGemido")
@onready var timer_nascimento: Timer = get_node_or_null("TimerNascimento")
@onready var audio_apresentacao: AudioStreamPlayer = get_node_or_null("aud5")
@onready var dor_mae: AudioStreamPlayer3D = get_node_or_null("AudioStreamPlayer3D3")
@onready var batimento: AudioStreamPlayer3D = get_node_or_null("batimento")
@onready var bebe: Node3D = get_node_or_null("bebe")

const ORDEM_PARAMENTACAO := ["btn_avental", "btn_escovacao", "btn_luva"] # altere a ordem aqui se precisar
const ETAPA_LIVRE := "btn_ajuda"
const TEXTOS_ETAPAS := {
	"btn_ajuda": "Chamar\najuda",
	"btn_avental": "Colocar\navental",
	"btn_escovacao": "Escovação\ndas mãos",
	"btn_luva": "Luva\nestéril"
}
const CHECKLIST := "ChecklistPreparo"

var preparo_ok := false
var _passo_paramentacao := 0
var _chamou_ajuda := false
var _piscando_erro := false
var _ja_entrou := false
var _doppler_ja_usado := false
var _gemidos_comecaram := false
var _repeticoes_feitas := 0

func _ready() -> void:
	# Conecta tudo por código: funciona mesmo que as conexões do editor estejam faltando.
	_conectar(timer_espera, "timeout", _on_timer_espera_timeout, "TimerEspera")
	_conectar(timer_gemido, "timeout", _on_timer_gemido_timeout, "TimerGemido")
	_conectar(timer_nascimento, "timeout", _on_timer_nascimento_timeout, "TimerNascimento")
	_conectar(batimento, "finished", _on_batimento_finished, "batimento")

	# O batimento não pode repetir sozinho: remove o loop antigo, se ele existir.
	if batimento:
		var loop_antigo := Callable(batimento, "_on_batimento_finished")
		if batimento.finished.is_connected(loop_antigo):
			batimento.finished.disconnect(loop_antigo)

	for no in [dor_mae, bebe]:
		if no == null:
			push_error("[sala] não encontrei AudioStreamPlayer3D3 ou bebe (confira os nomes)")
	print("[sala] pronto")
	_montar_quadrados()

func _conectar(origem: Object, sinal: StringName, metodo: Callable, nome: String) -> void:
	if origem == null:
		push_error("[sala] NÃO ENCONTRADO: " + nome + " (deve ser filho direto de Start, com esse nome exato)")
		return
	if not origem.is_connected(sinal, metodo):
		origem.connect(sinal, metodo)

## Chamado por direita.gd ao clicar na maçaneta da Sala de Parto.
func entrar_na_sala() -> void:
	print("[sala] entrar na sala | ja entrou: ", _ja_entrou)
	if _ja_entrou:
		return
	_ja_entrou = true
	if _doppler_ja_usado or timer_espera == null:
		return
	if audio_apresentacao:
		audio_apresentacao.play()
	_iniciar_espera()

## Chamado por direita.gd ao clicar na barriga com o doppler na mão.
func usar_doppler() -> void:
	if not preparo_ok:
		print("[sala] doppler bloqueado: checklist pendente")
		return
	print("[sala] usar doppler | ja usado: ", _doppler_ja_usado)
	if _doppler_ja_usado or batimento == null:
		return
	_doppler_ja_usado = true
	_ja_entrou = true
	if timer_espera:
		timer_espera.stop()
	_repeticoes_feitas = 0
	batimento.volume_db = 60.0
	batimento.play()
	print("[sala] batimento tocando: ", batimento.playing, " | stream: ", batimento.stream)

func _on_batimento_finished() -> void:
	# ignora um batimento que não veio do doppler
	print("[sala] batimento terminou | doppler_ja_usado: ", _doppler_ja_usado)
	if not _doppler_ja_usado or _gemidos_comecaram:
		return
	_repeticoes_feitas += 1
	if _repeticoes_feitas < repeticoes_coracao:
		batimento.play()
	else:
		timer_gemido.start()       # 10 s depois, os 
		print("[sala] TimerGemido iniciado: ", timer_gemido.wait_time, " s")

func _on_timer_espera_timeout() -> void:
	print("[sala] TimerEspera esgotou: doppler não usado")
	_doppler_ja_usado = true
	_comecar_gemidos()

func _on_timer_gemido_timeout() -> void:
	print("[sala] TimerGemido esgotou")
	_comecar_gemidos()

func _comecar_gemidos() -> void:
	if _gemidos_comecaram:
		return
	_gemidos_comecaram = true
	print("[sala] gemidos começaram")
	if dor_mae and not dor_mae.playing:
		dor_mae.play()
	timer_nascimento.start()       # 20 s de gemidos

func _on_timer_nascimento_timeout() -> void:
	print("[sala] TimerNascimento esgotou: nascimento")
	if dor_mae:
		dor_mae.stop()
	if bebe and bebe.has_method("start_birth_sequence"):
		bebe.call("start_birth_sequence")
	else:
		push_error("[sala] o bebe não tem start_birth_sequence")

func eh_preparo(nome: String) -> bool:
	return nome == ETAPA_LIVRE or nome in ORDEM_PARAMENTACAO

func _montar_quadrados() -> void:
	for nome in TEXTOS_ETAPAS:
		var q := get_node_or_null(CHECKLIST + "/" + nome)
		if q == null:
			push_error("[checklist] falta o nó " + CHECKLIST + "/" + nome)
			continue
		var texto := Label3D.new()
		texto.text = TEXTOS_ETAPAS[nome]
		texto.font_size = 48
		texto.modulate = Color.BLACK
		texto.outline_modulate = Color.WHITE
		texto.position = Vector3(0, -0.95, -0.6)
		texto.rotation.y = PI
		q.add_child(texto)
		_pintar_etapa(nome, Color.WHITE)

func _pintar_etapa(nome: String, cor: Color) -> void:
	var malha: MeshInstance3D = get_node_or_null(CHECKLIST + "/" + nome + "/MeshInstance")
	if malha == null:
		return
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = cor
	malha.material_override = mat

func clicar_preparo(nome: String) -> void:
	print("[checklist] clique=", nome, " passo=", _passo_paramentacao, " ajuda=", _chamou_ajuda)
	if preparo_ok or _piscando_erro:
		return
	if nome == ETAPA_LIVRE:
		_chamou_ajuda = true
	elif ORDEM_PARAMENTACAO.find(nome) < _passo_paramentacao:
		return
	elif nome == ORDEM_PARAMENTACAO[_passo_paramentacao]:
		_passo_paramentacao += 1
	else:
		_errar_sequencia()
		return
	_pintar_etapa(nome, Color.GREEN)
	if _chamou_ajuda and _passo_paramentacao == ORDEM_PARAMENTACAO.size():
		preparo_ok = true
		print("[checklist] COMPLETO")
		_concluir_sequencia()

func _errar_sequencia() -> void:
	print("[checklist] ordem errada, reiniciando")
	_piscando_erro = true
	_passo_paramentacao = 0
	for i in 3:
		for cor in [Color.RED, Color.WHITE]:
			for nome in TEXTOS_ETAPAS:
				_pintar_etapa(nome, cor)
			await get_tree().create_timer(0.25).timeout
	if _chamou_ajuda:
		_pintar_etapa(ETAPA_LIVRE, Color.GREEN)
	_piscando_erro = false

func _concluir_sequencia() -> void:
	for i in 3:
		for cor in [Color.GREEN, Color.WHITE]:
			for nome in TEXTOS_ETAPAS:
				_pintar_etapa(nome, cor)
			await get_tree().create_timer(0.2).timeout
	for nome in TEXTOS_ETAPAS:
		var q := get_node_or_null(CHECKLIST + "/" + nome)
		if q != null:
			q.visible = false
	_iniciar_espera()

func _iniciar_espera() -> void:
	if not (_ja_entrou and preparo_ok) or _doppler_ja_usado or timer_espera == null:
		return
	timer_espera.start()
	print("[sala] TimerEspera iniciado: ", timer_espera.wait_time, " s")
