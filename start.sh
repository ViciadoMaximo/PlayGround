#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT="${PORT:-3000}"
BUILT_DIR="$PROJECT_DIR/dist"
RUNNER_TEMP="${RUNNER_TEMP:-/home/runner/work/_temp}"
DEPLOYMENT_DIR="${OPENCODE_WEB_DIR:-$RUNNER_TEMP/omgithub-web}"
DEPLOYMENT_FILE="$DEPLOYMENT_DIR/deployment-output.json"

run() { /usr/bin/time -p "$@"; }
run bash -c 'cd "$1"' _ "$PROJECT_DIR"
cd "$PROJECT_DIR"
run mkdir -p "$BUILT_DIR" "$DEPLOYMENT_DIR"

# This is a dependency-free static project; Python's built-in server is the runtime.
if [[ -f package.json ]]; then
  run npm install
  run npm run build
else
  run python3 - "$PROJECT_DIR/index.html" "$BUILT_DIR/index.html" <<'PY'
from pathlib import Path
import sys

source = Path(sys.argv[1]).read_text()
out = Path(sys.argv[2])
markup = r'''<main class="app">
<header class="topbar"><div class="brand"><div class="brand-mark">✦</div><div><h1>Crónicas de Eryndor</h1><small>Un mundo por descubrir</small></div></div><div class="resource">◈ Oro <b class="gold">28</b></div><div class="resource">☼ Día <b class="top-day">12</b></div><button class="icon-btn" aria-label="Opciones">☰</button></header>
<section class="main"><aside class="left"><div class="map-wrap"><div class="map-title"><span>Mapa del reino</span><span>⌖</span></div><div class="map"><div class="road"></div><button class="zone" data-id="bosque">Bosque</button><button class="zone" data-id="montana">Picos de Nivar</button><button class="zone" data-id="valle">Aldara</button><button class="zone" data-id="costa">Bahía</button><button class="zone" data-id="ruinas">Ruinas</button></div></div><div class="location-card"><h3></h3><p></p></div><div class="npc-list"><h3>Personas cercanas</h3><div class="npc"><div class="avatar">☘</div><div><b>Mira la mercader</b><span>Siempre tiene novedades</span></div></div><div class="npc"><div class="avatar">⚔</div><div><b>Maestro Lian</b><span>Entrenador de Aldara</span></div></div></div></aside>
<section class="center"><div class="day-head"><div><h2 class="date-title">Día 12 de Veraño</h2><p>Una nueva jornada comienza en Eryndor.</p></div><div class="weather">☀️ Cielo despejado<b>18° · Brisa suave</b></div></div><article class="story"><div class="story-label"></div><h3></h3><p></p><div class="choices"></div></article></section>
<aside class="right"><div class="profile"><div class="profile-head"><div class="portrait">🧙</div><div><h3>Viajero <small>· Nivel 3</small></h3><span style="font:11px Arial;color:#77806d">Humano · Caminante</span></div></div><div class="bars"><div class="bar-row energy"><span>Energía</span><div class="bar"><i></i></div><span></span></div><div class="bar-row hunger"><span>Saciedad</span><div class="bar"><i></i></div><span></span></div><div class="bar-row health"><span>Salud</span><div class="bar"><i></i></div><span></span></div></div><div class="skills"><h4>Habilidades</h4><div class="skill"><span>Exploración</span><span>✦ ✦ ✧</span></div><div class="skill"><span>Supervivencia</span><span>✦ ✧ ✧</span></div><div class="skill"><span>Carisma</span><span>✦ ✦ ✧</span></div></div><div class="inventory"><h4>En tu mochila</h4><div class="items"></div></div></div></aside></section>
<footer class="bottom"><nav class="nav"><button class="active">◷<br>Diario</button><button>♧<br>Talentos</button><button>◇<br>Misiones</button></nav><div class="timeline"><span>🌤️ Mañana · 8:20</span><button class="advance">Terminar el día →</button></div><div class="bottom-status">Guardado en este dispositivo</div></footer>
<div class="toast" role="status"></div></main>'''
needle = '</style>\n</body>\n</html>\n<script>'
if needle not in source:
    raise SystemExit('Expected HTML shell was not found in index.html')
source = source.replace(needle, '</style>\n<body>\n' + markup + '\n<script>', 1)
source = source.replace("state.health+(c[0]==='◇'?12:5);", "state.health+(c[0]==='◇'?12:5));", 1)
render_anchor = "document.querySelector('.story>p').textContent=z.text;"
render_addition = "document.querySelector('.story>p').textContent=z.text;document.querySelector('.date-title').textContent=`Día ${state.day} de ${state.month}`;document.querySelector('.top-day').textContent=state.day;document.querySelector('.choices').innerHTML=z.choices.map((c,i)=>`<button class=\"choice\" data-choice=\"${i}\"><span class=\"choice-symbol\">${c[0]}</span><span><b>${c[1]}</b><small>${c[2]}</small></span><span class=\"cost\">${c[3]}</span></button>`).join('');document.querySelectorAll('.choice').forEach((b,i)=>b.onclick=()=>choose(i));localStorage.setItem('eryndor-save',JSON.stringify(state));"
if render_anchor not in source:
    raise SystemExit('Expected render hook was not found in index.html')
source = source.replace(render_anchor, render_addition, 1)
# Restore a conventional closing body tag; the original source ended its body before scripts.
if source.endswith('</html>') and '</body>' not in source:
    source = source[:-7] + '</body>\n</html>\n'
out.write_text(source)
PY
fi
run python3 - "$PROJECT_DIR" "$BUILT_DIR" "$DEPLOYMENT_FILE" <<'PY'
import json, pathlib, sys
project, built, target = map(pathlib.Path, sys.argv[1:])
target.write_text(json.dumps({"project": str(project.resolve()), "directory": str(built.resolve())}) + "\n")
PY
printf 'Serving %s on port %s\n' "$BUILT_DIR" "$PORT"
exec /usr/bin/time -p python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$BUILT_DIR"
