# Leonida · Costa Violeta

Importa `project.godot` en Godot 4 y pulsa F5. En Linux ejecuta `sh jugar.sh`. En Windows también puedes usar `JUGAR_LEONIDA.bat`, indicando la ruta de Godot con `GODOT` si no está en PATH.

Sin datos externos, el proyecto abre Costa Violeta: WASD para moverte o conducir, F para subir o bajar, espacio para saltar/frenar y R para reiniciar. Los edificios, palmeras y farolas vienen del [mapa compartido de Bahía Omega](https://github.com/32sosayon/bahia-omega/tree/main/mapa_compartido), incluido para jugar sin conexión. También hay una versión procedural de respaldo.

Si ya preparaste datos de tu propia instalación, conserva `baked/` junto a `project.godot` y configura `LEONIDA_DATA_DIR` para los datos auxiliares. Estos archivos no se incluyen ni son necesarios para Costa Violeta.

## Fantasma Contrarreloj

![Ilustración de fantasma contrarreloj](docs/mejora.svg)

Sube al coche rosa con F, completa los cinco controles y pulsa R para volver a correr contra tu mejor vuelta. El récord se guarda localmente.
