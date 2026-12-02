# leonida-godot

## Linux

Instala Godot 4.4 o posterior. En una terminal, desde el clon:

```sh
./jugar.sh               # importa y abre el juego
./jugar.sh --costa       # fuerza Costa Violeta, sin archivos de otro juego
./jugar.sh --comprobar --costa  # prueba breve sin ventana
```

Si Godot no está en PATH, usa `GODOT=/ruta/a/godot ./jugar.sh`. El proyecto usa el renderizador de compatibilidad OpenGL.

### Mundo opcional desde tus archivos locales

El arranque sin datos abre **Costa Violeta**. Para usar el mapa opcional, necesitas los datos previamente extraídos de tu propia copia legal, en el formato que usa este proyecto (`world_chunks`, `models`, `textures`). Este repositorio no incluye esos archivos ni un extractor. Pon los datos en `data/` o indica una ruta **absoluta**; usa la misma ruta al hornear y jugar:

```sh
export LEONIDA_DATA_DIR='/ruta/a/mis datos extraídos'
node tools/bake_chunks.js
./jugar.sh
```

La salida en `baked/` y la carpeta `data/` no se versionan. La captura de diagnóstico se escribe en `user://shot.png`, en el directorio de usuario de Godot.
