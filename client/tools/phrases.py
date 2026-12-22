"""Frases habladas del juego: clave del archivo -> texto que se pronuncia."""

PHRASES = {
    # cantos
    'envido': '¡Envido!',
    'envido_envido': '¡Envido, envido!',
    'real_envido': '¡Real envido!',
    'falta_envido': '¡Falta envido!',
    'flor': '¡Flor!',
    'con_flor_envido': '¡Con flor envido!',
    'contraflor_al_resto': '¡Contra flor al resto!',  # separado se pronuncia mejor
    'truco': '¡Truco!',
    'retruco': '¡Quiero retruco!',
    'vale_cuatro': '¡Quiero vale cuatro!',
    # respuestas
    'quiero': '¡Quiero!',
    'quiero_dale': '¡Quiero, dale!',
    'no_quiero': 'No quiero.',
    'no_no_quiero': 'No, no quiero.',
    'con_flor_quiero': '¡Con flor quiero!',
    'con_flor_me_achico': 'Con flor me achico.',
    # mazo
    'me_voy_al_mazo': 'Me voy al mazo.',
    'al_mazo': 'Al mazo.',
    # envido / flor resueltos
    'son_buenas': 'Son buenas.',
}
for n in range(0, 60):          # envido: de 0 a 59 (dos piezas: 30 + 29)
    PHRASES[f'tengo_{n}'] = f'Tengo {n}.'
for n in range(20, 88):         # flor: de 20 a 87 (tres piezas: 30 + 29 + 28)
    PHRASES[f'flor_de_{n}'] = f'Flor de {n}.'
