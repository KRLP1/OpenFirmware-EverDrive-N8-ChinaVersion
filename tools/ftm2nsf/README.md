# ftm2nsf

Convierte un módulo de FamiTracker (`.ftm`) en `.nsf` sin Windows:

```
git clone https://github.com/Dn-Programming-Core-Management/Dn-FamiTracker
python3 -I ftm2nsf.py cancion.ftm cancion.nsf --driver Dn-FamiTracker/Source/drivers/asm [--cc65 RUTA/bin]
```

Arma los datos como el exportador de Dn-FamiTracker (`Compiler.cpp`, `PatternCompiler.cpp`, GPL) y ensambla su driver
con `ca65` solo con los chips del módulo. El driver con todos los chips a la vez ocupa 11 KB de los 12 KB fijos y deja
1,1 KB para instrumentos y secuencias; con cuatro chips quedan 2,6 KB.

Hecho para archivos 4.x de FamiTracker con la consola, VRC6, MMC5, N163 y FDS. Sin hacer (se para y lo dice): VRC7, 5B,
grooves y tablas de afinación. Las tablas de notas calculadas salen iguales a las del driver.
