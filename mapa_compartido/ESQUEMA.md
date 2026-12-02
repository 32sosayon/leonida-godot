# mapa_compartido/1 — esquema

Un único `mapa_compartido.json` que leen todos los juegos (leonida-city, bahia-omega, caos-2d-v2, gta6-minecraft-caos, neon-coast).
Se genera con `node tools/gen_mapa_compartido.js` (en leonida-city) desde `scripts/costa_violeta.gd`, `scripts/city.gd` y `gta6-minecraft-caos/www/mapas.js`.
Unidades: metros. Ejes: x = este (hacia el mar), z = sur, y = arriba. Puntos 2D son `[x, z]`, 3D `[x, y, z]`.

```
esquema, version, unidad, ejes, generado_por, fuentes[]
distritos
  costa_violeta                      distrito jugable (~140 x 160 m)
    calles[]      {id, tipo(avenida|calle|peatonal), a[x,z], b[x,z], ancho, doble_sentido}
    aceras[]      {eje:'x'|'z', x|z, z0,z1|x0,x1, ancho}
    manzanas[]    {id, x0,x1,z0,z1, edificios[ids]}
    edificios[]   {id, x,z, w,d, alto, tono(#hex), fila,col, tipo(residencial|hotel|tienda|banco), letrero?}
    tiendas[]     {id, edificio, nombre, puerta[x,z], categoria}
    banco[]       {id, edificio, nombre, puerta[x,z]}
    palmeras[]    {x,z,alto}      farolas[] {x,z,color}
    portales[]    {id, desde, pos[x,y,z], radio, destino, destino_pos, nota}
    spawns        {jugador[x,y,z], coche[x,y,z], peatones{x0,x1,z0,z1,cantidad}, trafico{circuito,max}}
    rutas         {carrera[[x,z]..], bucle[[x,z]..], entregas[[x,z]..]}
    zonas[]       {id, tipo(asfalto|arena|agua|limite), x0,x1,z0,z1}
  ciudad_infinita                    generada por reglas (no lista): chunk 60 m, 4 lotes/chunk,
    origen, chunk, radio_carga, parque_prob, alto{min,max,curva}, ancho{min,max}, chunk_gato, paletas[],
    hash (formula), portales[], muestra_hash[] (valores de referencia para verificar el hash en cada motor)
temas_cuadricula                     {cubos, bahia, sombra}: rejilla 40x40 de celdas de 6 m (alturas en bloques)
    {nombre, celda_m, origen_celda, ancho, alto, formula, alturas[fila][col], mar_x, cielo{hor,top}}
```

## Cargadores y verificación
- GDScript: `mapa_compartido.gd` (`MapaCompartido.cargar/validar/resumen/huella/selftest`).
- JS (navegador/Capacitor/Node): `mapa_compartido.js` (`MapaCompartido.cargar(url)`, `.selftest(ruta)`).
- La **huella** es una cadena de conteos y sumas (`edificios=24;tiendas=6;...;sum_temas=15545`). GDScript y JS imprimen exactamente la misma.
- `tools/verificar_cruzado.js` (leonida-city) compara el SHA-256 del JSON y la huella de cada repo conectado.

## Personajes (no forman parte del JSON)
`people.gd` (Godot) y `people.js` (three.js): piel procedural con poros/pecas, ojos, pelo de mechones que crece, 6 peinados, peatones variados.
100 % generado por código: no usa skins ni texturas de GTA/Rockstar/Mojang (los repos son públicos).
