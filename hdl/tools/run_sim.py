#!/usr/bin/env python3
"""Run self-checking vvp benches; propagate fatal exits and legacy FALLO output.

Los bancos no comparten nada (cada uno es un proceso vvp), así que corren en paralelo: N8_SIM_JOBS procesos (por
defecto, los núcleos menos dos). La salida sale en el orden pedido, con lo que tardó cada uno. Sin volcado VCD (N8_SIM_VCD=1 lo deja)."""
import concurrent.futures as cf
import os,re,subprocess,sys,time
from pathlib import Path


# bancos que se reparten solos con +partes=N +parte=K
PARTES={'tb_ss_mapas':21,'tb_eeprom_direct':3,'tb_parada117':12,'tb_parada117_nes':12}


def correr(tarea):
 argument,extra=tarea
 path=Path(argument).resolve()
 t0=time.monotonic()
 result=subprocess.run(['vvp','-n',str(path)]+([] if os.environ.get('N8_SIM_VCD') else ['-none'])+extra,cwd=path.parent,capture_output=True,text=True,errors='replace')
 return ' '.join([path.stem]+extra),result.returncode,result.stdout+result.stderr,time.monotonic()-t0


def main():
 failed=[]
 jobs=int(os.environ.get('N8_SIM_JOBS',0)) or max(1,(os.cpu_count() or 2)-2)
 tareas=[]
 for a in sys.argv[1:]:
  n=PARTES.get(Path(a).stem,1)
  # (tb_ss_mapas: lo que va detrás de los vectores, solo en la parte 0)
  tareas+=[(a,([f'+partes={n}',f'+parte={k}'] if n>1 else [])+(['+solo_vec'] if k and Path(a).stem=='tb_ss_mapas' else [])) for k in range(n)]
 with cf.ThreadPoolExecutor(jobs) as pool:
  for stem,code,output,secs in pool.map(correr,tareas):
   print(f'== {stem} ({secs:.0f} s)',flush=True)
   for line in output.splitlines():
    if 'VCD info' not in line and '$finish' not in line:print(line)
   if code or re.search(r'\b(?:FALLO|FALLARON|FATAL)\b',output):failed.append(stem)
 if failed:print('Failed benches: '+', '.join(failed),file=sys.stderr)
 return bool(failed)


if __name__=='__main__':raise SystemExit(main())
