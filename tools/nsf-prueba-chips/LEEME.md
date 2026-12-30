# Música de prueba de los seis chips

`chips.s` toca un la (440 Hz) en cada chip de expansión, para probar el 124.RBF en la consola. La pista 1 los hace sonar por
turno (VRC6, VRC7, FDS, MMC5, Namco 163 y Sunsoft 5B, un segundo cada uno); las pistas 2-7, uno solo; la 8, los seis a la vez.

```bash
python3 tools/nsf-prueba-chips/hacer.py /tmp/chips
```

Deja `chips.nsfe` (con el nombre y la duración de cada pista) y `chips.nsf`. Todos los chips deben dar la misma nota.
