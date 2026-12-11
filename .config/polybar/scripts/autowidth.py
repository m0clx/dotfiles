#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
autowidth.py — Ancho dinámico para las barras de polybar.

Calcula el ancho real que necesita cada barra a partir del texto que muestran
sus módulos en ese momento y lo escribe en ~/.config/polybar/dynamic.ini
(archivo que config.ini incluye con include-file). En modo --watch vigila los
cambios y reinicia cada barra (polybar-msg cmd restart, mismo PID) cuando su
ancho o su posición cambian 28px o más.

Métricas calibradas a mano contra polybar 3.7.2 en este equipo:
  * ancho de glifo  = advance(unidades)/unitsPerEm * size_pt * DPI/72,
                       redondeado a píxeles POR GLIFO (igual que pango con hinting)
  * padding         = valor sin unidad son "ch" (ancho de glifo de font-0);
                      también acepta sufijos px/pt
  * module-margin   = hueco entre módulos = 2 * margen (los márgenes junto a los
                      bordes de la barra NO se dibujan)
  * label-*-padding = valor * ancho de glifo, a cada lado de la etiqueta
  * label-maxlen    = recorta el texto a N caracteres (sin elipsis extra)

Uso:
  autowidth.py --show     # imprimir cálculo sin escribir nada
  autowidth.py --update   # recalcular y escribir dynamic.ini si cambió
  autowidth.py --watch    # vigilar y reiniciar barras al cambiar (daemon)
"""

from __future__ import annotations

import argparse
import fcntl
import os
import re
import struct
import subprocess
import sys
import time
from pathlib import Path

# --------------------------------------------------------------------------
# Configuración
# --------------------------------------------------------------------------
CONFIG_DIR = Path(os.path.expanduser("~/.config/polybar"))
CONFIG_FILE = CONFIG_DIR / "config.ini"
DYNAMIC_FILE = CONFIG_DIR / "dynamic.ini"
LOCK_FILE = Path("/tmp/polybar-autowidth.lock")
LOG_FILE = Path("/tmp/polybar-autowidth.log")

DPI = 96.0          # calibrado: font size=8 -> 7px/glifo, size=16 -> 13px/glifo
EDGE = 10           # margen lateral respecto a los bordes del monitor
MIN_GAP = 12        # separación mínima que queremos entre barras
MIN_BAR = 60        # ancho mínimo de una barra
MAX_LOG = 200_000   # bytes máximos del log antes de recortarlo

INTERVAL = 5.0      # segundos entre revisiones        (elegido por el usuario)
THRESHOLD = 28      # px de diferencia para reiniciar  (elegido por el usuario)
COOLDOWN = 4.0      # espera mínima entre reinicios
GROW = 7            # px de más que aguantamos antes de ensanchar (≈1 carácter)
DEBUG = os.environ.get("AUTOWIDTH_DEBUG") == "1"   # log por cada pasada
EXEC_TIMEOUT = 0.8  # segundos máximos para los exec de los módulos
EXEC_TTL = 2.0      # segundos que se cachea la salida de un exec
EXEC_TTL_SLOW = 60.0  # ... si el exec resulta lento
TRAY_FALLBACK = 24  # px de bandeja si aún no corre la barra

VAR_RE = re.compile(r"\$\{([^}]+)\}")


def log(msg: str) -> None:
    line = f"{time.strftime('%Y-%m-%d %H:%M:%S')} {msg}"
    try:
        if LOG_FILE.exists() and LOG_FILE.stat().st_size > MAX_LOG:
            LOG_FILE.write_text("")
        with LOG_FILE.open("a") as fh:
            fh.write(line + "\n")
    except OSError:
        pass


def sh(cmd, timeout=5.0, shell=False):
    """Ejecuta un comando y devuelve stdout (o '' si falla)."""
    try:
        res = subprocess.run(
            cmd, shell=shell, capture_output=True, text=True, timeout=timeout
        )
        return res.stdout if res.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        return ""


# --------------------------------------------------------------------------
# Lectura de la config de polybar (incluye include-file y ${...})
# --------------------------------------------------------------------------
def parse_ini(path, out=None, seen=None) -> dict:
    if out is None:
        out = {}
    if seen is None:
        seen = set()
    path = Path(os.path.expanduser(str(path)))
    try:
        real = path.resolve()
    except OSError:
        real = path
    if real in seen or not path.is_file():
        return out
    seen.add(real)

    section = None
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return out

    for raw in text.splitlines():
        line = raw.strip()
        if not line or line[0] in ";#":
            continue
        if line.startswith("[") and line.endswith("]"):
            section = line[1:-1].strip()
            out.setdefault(section, {})
            continue
        if "=" not in line:
            continue
        key, value = line.split("=", 1)
        key, value = key.strip(), value.strip()
        if key == "include-file":
            parse_ini(value.strip('"'), out, seen)
            continue
        if section is None:
            continue
        out[section][key] = unquote(value)
    return out


def substitute(value: str, sections: dict) -> str:
    """Resuelve ${colors.x} y ${env:VAR:pordefecto}."""

    def repl(m):
        ref = m.group(1).strip()
        if ref.startswith("env:"):
            name, _, default = ref[4:].partition(":")
            return os.environ.get(name, default)
        if "." in ref:
            sec, _, key = ref.partition(".")
            return sections.get(sec, {}).get(key, m.group(0))
        return m.group(0)

    for _ in range(5):
        new = VAR_RE.sub(repl, value)
        if new == value:
            break
        value = new
    return value


def unquote(value: str) -> str:
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
        return value[1:-1]
    return value


def load_config() -> dict:
    cfg = parse_ini(CONFIG_FILE)
    for sect in cfg.values():
        for key in list(sect):
            sect[key] = substitute(sect[key], cfg)
    return cfg


# --------------------------------------------------------------------------
# Métricas de fuente (TTF) — calibradas contra polybar
# --------------------------------------------------------------------------
class Font:
    def __init__(self, path: str):
        self.path = path
        self.upem = 1000
        self._adv = {}
        self._gid = {}
        self._ok = False
        try:
            data = open(path, "rb").read()
        except OSError:
            return
        self.data = data
        try:
            self._parse()
            self._ok = True
        except Exception:
            self._ok = False

    def _u16(self, o):
        return struct.unpack(">H", self.data[o:o + 2])[0]

    def _s16(self, o):
        return struct.unpack(">h", self.data[o:o + 2])[0]

    def _u32(self, o):
        return struct.unpack(">I", self.data[o:o + 4])[0]

    def _parse(self):
        num_tables = self._u16(4)
        tables = {}
        for i in range(num_tables):
            off = 12 + 16 * i
            tag = self.data[off:off + 4].decode("latin1")
            tables[tag] = (self._u32(off + 8), self._u32(off + 12))
        if "head" not in tables or "hmtx" not in tables:
            raise ValueError("tablas ausentes")
        self.upem = self._u16(tables["head"][0] + 18) or 1000
        self.num_h_metrics = self._s16(tables["hhea"][0] + 34)
        self.num_glyphs = self._u16(tables["maxp"][0] + 4)
        self.hmtx = tables["hmtx"][0]
        # cmap: preferir (3,1) / (3,10) / (0,x)
        cm = tables.get("cmap", (0, 0))[0]
        best = None
        if cm:
            n = self._u16(cm + 2)
            for i in range(n):
                o = cm + 4 + 8 * i
                pid, eid, off = self._u16(o), self._u16(o + 2), self._u32(o + 4)
                score = {(3, 10): 3, (3, 1): 3, (0, 4): 2, (0, 3): 2, (0, 6): 1}.get((pid, eid), 0)
                if score and (best is None or score > best[0]):
                    best = (score, cm + off)
        self.cmap = best[1] if best else 0

    def _glyph(self, ch: str) -> int:
        if ch in self._gid:
            return self._gid[ch]
        gid = 0
        cp = ord(ch)
        sub = self.cmap
        if sub:
            fmt = self._u16(sub)
            if fmt == 4:
                seg_x2 = self._u16(sub + 6)
                segs = seg_x2 // 2
                ends = [self._u16(sub + 14 + 2 * i) for i in range(segs)]
                for i in range(segs):
                    if cp <= ends[i]:
                        start = self._u16(sub + 16 + seg_x2 + 2 * i)
                        if cp < start:
                            gid = 0
                            break
                        delta = self._s16(sub + 16 + seg_x2 * 2 + 2 * i)
                        ro_off = sub + 16 + seg_x2 * 3 + 2 * i
                        ro = self._u16(ro_off)
                        if ro == 0:
                            gid = (cp + delta) & 0xFFFF
                        else:
                            gi = ro_off + ro + 2 * (cp - start)
                            g = self._u16(gi)
                            gid = 0 if g == 0 else (g + delta) & 0xFFFF
                        break
            elif fmt == 6:
                first = self._u16(sub + 6)
                cnt = self._u16(sub + 8)
                gid = self._u16(sub + 10 + 2 * (cp - first)) if first <= cp < first + cnt else 0
            elif fmt == 12:
                ngroups = self._u32(sub + 12)
                for i in range(ngroups):
                    o = sub + 16 + 12 * i
                    s, e, g = self._u32(o), self._u32(o + 4), self._u32(o + 8)
                    if s <= cp <= e:
                        gid = g + (cp - s)
                        break
        self._gid[ch] = gid
        return gid

    def advance_units(self, ch: str) -> int:
        if ch in self._adv:
            return self._adv[ch]
        gid = self._glyph(ch)
        if gid and gid < self.num_glyphs and self.num_h_metrics:
            if gid < self.num_h_metrics:
                units = self._u16(self.hmtx + 4 * gid)
            else:
                units = self._u16(self.hmtx + 4 * (self.num_h_metrics - 1))
        else:
            units = self._glyph_advance_fallback(ch)
        if units <= 0:
            units = self._glyph_advance_fallback(ch)
        self._adv[ch] = units
        return units

    def _glyph_advance_fallback(self, ch: str) -> int:
        # glifo ausente -> usa el de 'M' (fuentes monoespaciadas) o un 60% de em
        return self._adv.get("M") or int(self.upem * 0.6)

    def advance_px(self, ch: str, size: float) -> int:
        """Ancho en px de un glifo, redondeado como hace pango con hinting."""
        ratio = self.advance_units(ch) / float(self.upem)
        return int(round(ratio * size * DPI / 72.0))


_FONT_FILES: dict = {}
_FONTS: dict = {}


def font_file(family: str) -> str:
    if family not in _FONT_FILES:
        path = sh(["fc-match", "-f", "%{file}", family], timeout=5).strip()
        _FONT_FILES[family] = path
    return _FONT_FILES[family]


def get_font(family: str) -> Font:
    if family not in _FONTS:
        path = font_file(family)
        _FONTS[family] = Font(path) if path else Font("")
    return _FONTS[family]


def parse_font(value: str):
    """'SpaceMono Nerd Font:size=8;2' -> (familia, size en pt)"""
    value = unquote(value)
    m = re.search(r"size\s*=\s*([\d.]+)", value)
    size = float(m.group(1)) if m else 10.0
    family = value.split(":")[0].strip() or "monospace"
    return family, size


def parse_len(value, ch_unit: float) -> float:
    """'3' (ch), '3px', '3pt', '3em' -> píxeles."""
    if value is None:
        return 0.0
    v = str(value).strip()
    m = re.match(r"^(-?[\d.]+)\s*(px|pt|em|ch)?$", v)
    if not m:
        return 0.0
    num = float(m.group(1))
    unit = m.group(2)
    if unit == "px":
        return num
    if unit == "pt":
        return num * DPI / 72.0
    if unit == "em":
        return num * 10.0 * DPI / 72.0  # tamaño por defecto aproximado
    return num * ch_unit  # sin unidad o 'ch'


# --------------------------------------------------------------------------
# Ejecución de los exec de los módulos (con caché)
# --------------------------------------------------------------------------
class ExecCache:
    """Ejecuta los exec de los módulos con timeout y caché.

    Devuelve (ok, salida): ok = código de salida 0 (para exec-if),
    salida = texto del módulo (para exec).
    """

    def __init__(self):
        self._data = {}
        self._slow = set()

    def run(self, key: str, cmd: str):
        if not cmd:
            return True, ""
        now = time.time()
        ttl = EXEC_TTL_SLOW if key in self._slow else EXEC_TTL
        hit = self._data.get(key)
        if hit and now - hit[0] < ttl:
            return hit[1], hit[2]
        try:
            res = subprocess.run(
                cmd, shell=True, capture_output=True, text=True, timeout=EXEC_TIMEOUT
            )
            out, ok = res.stdout, res.returncode == 0
        except subprocess.TimeoutExpired:
            self._slow.add(key)
            return (hit[1], hit[2]) if hit else (False, "")
        except OSError:
            return (hit[1], hit[2]) if hit else (False, "")
        self._data[key] = (now, ok, out)
        return ok, out


# --------------------------------------------------------------------------
# Propiedades de X / del WM
# --------------------------------------------------------------------------
def _display():
    try:
        from Xlib import display
        return display.Display()
    except Exception:
        return None


def screen_size() -> tuple:
    d = _display()
    if d:
        try:
            size = (d.screen().width_in_pixels, d.screen().height_in_pixels)
            d.close()
            return size
        except Exception:
            pass
    out = sh(["xdotool", "getdisplaygeometry"]).split()
    if len(out) == 2:
        return int(out[0]), int(out[1])
    return 1920, 1080


def active_window_info():
    """-> (clase, título) de la ventana activa, o (None, None)."""
    wid = sh(["xdotool", "getactivewindow"], timeout=3).strip()
    if not wid.isdigit():
        return None, None
    cls = sh(["xdotool", "getwindowclassname", wid], timeout=3).strip() or None
    title = sh(["xdotool", "getwindowname", wid], timeout=3).strip() or None
    if cls or title:
        return cls, title
    # respaldo por X
    d = _display()
    if not d:
        return None, None
    try:
        from Xlib import X
        root = d.screen().root
        atom = d.intern_atom("_NET_ACTIVE_WINDOW")
        prop = root.get_full_property(atom, X.AnyPropertyType)
        if not prop or not prop.value or not prop.value[0]:
            return None, None
        win = d.create_resource_object("window", prop.value[0])
        wm_class = win.get_wm_class() or (None, None)
        return wm_class[1], win.get_wm_name()
    except Exception:
        return None, None
    finally:
        try:
            d.close()
        except Exception:
            pass


def workspace_names():
    out = sh(["bspc", "query", "-D", "--names"]).split()
    if out:
        return out
    d = _display()
    if d:
        try:
            from Xlib import X
            root = d.screen().root
            nprop = root.get_full_property(d.intern_atom("_NET_NUMBER_OF_DESKTOPS"), X.AnyPropertyType)
            n = int(nprop.value[0]) if nprop and nprop.value else 0
            dprop = root.get_full_property(d.intern_atom("_NET_DESKTOP_NAMES"), X.AnyPropertyType)
            names = []
            if dprop and dprop.value:
                raw = dprop.value
                blob = raw if isinstance(raw, bytes) else bytes(raw)
                names = [s.decode("utf-8", "replace") for s in blob.split(b"\0") if s]
            if not names:
                names = [str(i + 1) for i in range(n)]
            return names[:n] if n else names
        except Exception:
            pass
        finally:
            try:
                d.close()
            except Exception:
                pass
    return []


def bar_windows() -> dict:
    """{'left': id_ventana, ...} de las barras que están corriendo."""
    ids = {}
    out = sh(["xdotool", "search", "--class", "Polybar"])
    for wid in out.split():
        name = sh(["xdotool", "getwindowname", wid], timeout=3).strip()
        if name.startswith("polybar-"):
            ids[name.split("-")[1].split("_")[0]] = wid
    return ids


def window_geometry(wid: str):
    out = sh(["xdotool", "getwindowgeometry", "--shell", wid], timeout=3)
    vals = dict(re.findall(r"^(\w+)=(.+)$", out, re.M))
    try:
        return int(vals["X"]), int(vals["Y"]), int(vals["WIDTH"]), int(vals["HEIGHT"])
    except (KeyError, ValueError):
        return None


def tray_width(bar_name: str, windows: dict):
    """Ancho del contenedor de la bandeja (hijo de la ventana de la barra)."""
    wid = windows.get(bar_name)
    if not wid:
        return None
    d = _display()
    if not d:
        return None
    try:
        win = d.create_resource_object("window", int(wid))
        kids = win.query_tree().children
        widths = []
        for kid in kids:
            try:
                widths.append(kid.get_geometry().width)
            except Exception:
                pass
        return max(widths) if widths else 0
    except Exception:
        return None
    finally:
        try:
            d.close()
        except Exception:
            pass


def pulse_has_label(mod: dict) -> bool:
    return "<label>" in mod.get("format-volume", "")


def pulse_label_text(mod: dict):
    """'50%' aproximado para format-volume con <label>."""
    try:
        res = subprocess.run(
            ["pactl", "get-sink-volume", "@DEFAULT_SINK@"],
            capture_output=True, text=True, timeout=1,
        )
        m = re.search(r"(\d+)%", res.stdout)
        if m:
            return f"{m.group(1)}%"
    except (OSError, subprocess.SubprocessError):
        pass
    return "50%"


def meminfo_tokens():
    tokens = {}
    try:
        info = {}
        for line in Path("/proc/meminfo").read_text().splitlines():
            k, _, v = line.partition(":")
            info[k.strip()] = float(v.strip().split()[0])  # kB
    except (OSError, ValueError, IndexError):
        return tokens
    total = info.get("MemTotal", 0.0)
    avail = info.get("MemAvailable", info.get("MemFree", 0.0))
    used = max(total - avail, 0.0)
    swap_t = info.get("SwapTotal", 0.0)
    swap_u = max(swap_t - info.get("SwapFree", 0.0), 0.0)
    tokens.update({
        "%gb_total%": f"{total / 1024 / 1024:.2f} GiB",
        "%gb_used%": f"{used / 1024 / 1024:.2f} GiB",
        "%gb_free%": f"{avail / 1024 / 1024:.2f} GiB",
        "%mb_total%": f"{total / 1024:.2f} MiB",
        "%mb_used%": f"{used / 1024:.2f} MiB",
        "%mb_free%": f"{avail / 1024:.2f} MiB",
        "%percentage_used%": f"{(used / total * 100) if total else 0:.0f}",
        "%percentage_free%": f"{(avail / total * 100) if total else 0:.0f}",
        "%gb_swap_total%": f"{swap_t / 1024 / 1024:.2f} GiB",
        "%gb_swap_used%": f"{swap_u / 1024 / 1024:.2f} GiB",
        "%percentage_swap_used%": f"{(swap_u / swap_t * 100) if swap_t else 0:.0f}",
    })
    return tokens


def apply_tokens(text: str, tokens: dict) -> str:
    for key, val in tokens.items():
        text = text.replace(key, val)
    # tokens no resueltos -> valor prudente de 2 caracteres
    return re.sub(r"%[a-z_]+%", "00", text)


# --------------------------------------------------------------------------
# Contexto de medición
# --------------------------------------------------------------------------
class Ctx:
    def __init__(self, cfg: dict, windows: dict, exec_cache: ExecCache):
        self.cfg = cfg
        self.windows = windows
        self.exec_cache = exec_cache
        self._fonts = {}      # (barra, indice) -> (familia, size)
        self._widths = {}
        self.warnings = []

    # -- fuentes ---------------------------------------------------------
    def font_info(self, bar: str, idx: int):
        key = (bar, idx)
        if key not in self._fonts:
            sect = self.cfg.get(f"bar/{bar}", {})
            raw = sect.get(f"font-{idx - 1}", "") or sect.get("font-0", "")
            self._fonts[key] = parse_font(raw) if raw else ("monospace", 10.0)
        return self._fonts[key]

    def ch(self, bar: str, idx: int = 1) -> float:
        """Ancho de un carácter ('ch') para esa fuente, redondeado a px."""
        family, size = self.font_info(bar, idx)
        font = get_font(family)
        return max(1.0, round(font.advance_px("M", size)))

    def w(self, text, bar: str, idx: int = 1) -> int:
        if not text:
            return 0
        family, size = self.font_info(bar, idx)
        font = get_font(family)
        ck = (family, size, text)
        if ck not in self._widths:
            self._widths[ck] = sum(font.advance_px(c, size) for c in str(text))
        return self._widths[ck]

    def note(self, msg: str):
        self.warnings.append(msg)

    # -- módulos ---------------------------------------------------------
    def module_width(self, name: str, bar: str) -> int:
        mod = self.cfg.get(f"module/{name}")
        if mod is None:
            self.note(f"módulo desconocido: {name}")
            return 0
        try:
            return self._module_width(mod, bar)
        except Exception as exc:  # nunca romper el cálculo por un módulo
            self.note(f"error en módulo {name}: {exc}")
            return 0

    def _fmt_and_label(self, mod: dict, bar: str, default_label: str = ""):
        """Devuelve el ancho de (format + <label>) y el texto del label."""
        fmt = mod.get("format", "<label>")
        label_tmpl = mod.get("label", default_label)
        label_font = int(mod.get("label-font", 1) or 1)
        fmt_font = int(mod.get("format-font", 1) or 1)
        return fmt, label_tmpl, label_font, fmt_font

    def _module_width(self, mod: dict, bar: str) -> int:
        typ = mod.get("type", "")
        prefix = mod.get("format-prefix", "")
        prefix_font = int(mod.get("format-prefix-font", 1) or 1)
        w = self.w(prefix, bar, prefix_font) if prefix else 0

        if typ == "custom/text":
            return max(self._custom_text_width(mod, bar), w)

        if typ == "custom/script":
            if mod.get("exec-if"):
                ok, _ = self.exec_cache.run(f"{bar}:{mod['exec-if']}", mod["exec-if"])
                if not ok:
                    return 0
            _, out = self.exec_cache.run(
                f"{bar}:{mod.get('exec', '')}", mod.get("exec", "")
            )
            first = out.splitlines()[0] if out.splitlines() else ""
            if not first.strip():
                return 0
            tmpl = mod.get("label", "%output%")
            text = tmpl.replace("%output%", first.strip())
            maxlen = int(mod.get("label-maxlen", 0) or 0)
            if maxlen:
                text = text[:maxlen]
            w += self.w(text, bar, int(mod.get("label-font", 1) or 1))
            fmt = mod.get("format", "<label>")
            if "<label>" in fmt:
                w += self.w(fmt.replace("<label>", ""), bar, int(mod.get("format-font", 1) or 1))
            elif fmt:
                w += self.w(fmt, bar, int(mod.get("format-font", 1) or 1))
            return w

        if typ == "internal/date":
            date_fmt = mod.get("date", "%H:%M:%S")
            try:
                now = time.strftime(date_fmt)
            except (ValueError, TypeError):
                now = date_fmt
            tmpl = mod.get("label", "%date%")
            text = tmpl.replace("%date%", now).replace("%time%", now)
            maxlen = int(mod.get("label-maxlen", 0) or 0)
            if maxlen:
                text = text[:maxlen]
            w += self.w(text, bar, int(mod.get("label-font", 1) or 1))
            fmt = mod.get("format", "<label>")
            if "<label>" in fmt:
                w += self.w(fmt.replace("<label>", ""), bar, int(mod.get("format-font", 1) or 1))
            return w

        if typ == "internal/xwindow":
            cls, title = active_window_info()
            tmpl = mod.get("label", "%title%")
            if cls or title:
                text = tmpl.replace("%class%", cls or "").replace("%title%", title or "")
                if "%instance%" in text:
                    text = text.replace("%instance%", "")
            else:
                text = mod.get("label-empty", "")
            maxlen = int(mod.get("label-maxlen", 0) or 0)
            if maxlen:
                text = text[:maxlen]
            w += self.w(text, bar, int(mod.get("label-font", 1) or 1))
            fmt = mod.get("format", "<label>")
            if "<label>" in fmt:
                w += self.w(fmt.replace("<label>", ""), bar, int(mod.get("format-font", 1) or 1))
            return w

        if typ == "internal/xworkspaces":
            names = workspace_names() or ["1"]
            states = [
                ("label-active", "label-active-padding"),
                ("label-occupied", "label-occupied-padding"),
                ("label-empty", "label-empty-padding"),
                ("label-urgent", "label-urgent-padding"),
            ]
            per_ws = 0
            for lkey, pkey in states:
                label = mod.get(lkey)
                if label is None:
                    continue
                font_idx = int(mod.get(f"{lkey}-font", 1) or 1)
                if "%name%" in label:
                    cand = max(
                        (self.w(label.replace("%name%", nm), bar, font_idx) for nm in names),
                        default=self.w(label, bar, font_idx),
                    )
                else:
                    cand = self.w(label, bar, font_idx)
                pad = parse_len(mod.get(pkey, 0), self.ch(bar, 1))
                per_ws = max(per_ws, cand + 2 * pad)
            sep = mod.get("label-separator", "")
            total = per_ws * len(names)
            if sep:
                total += self.w(sep, bar, 1) * max(0, len(names) - 1)
            return total

        if typ == "internal/pulseaudio":
            muted = self._pulse_muted()
            if muted and "label-muted" in mod:
                text = mod["label-muted"]
                font = int(mod.get("label-muted-font", 1) or 1)
                return max(w, self.w(text, bar, font))
            fmt = mod.get("format-volume", "<label>")
            if "<label>" in fmt:
                lbl = mod.get("label", "%percentage%%")
                lbl = lbl.replace("%percentage%", pulse_label_text(mod).rstrip("%"))
                w += self.w(fmt.replace("<label>", lbl), bar, int(mod.get("format-font", 1) or 1))
            else:
                w += self.w(fmt, bar, int(mod.get("format-volume-font", 1) or 1))
            return w

        if typ == "internal/memory":
            tokens = meminfo_tokens()
            tmpl = mod.get("label", "")
            if tmpl:
                w += self.w(apply_tokens(tmpl, tokens), bar, int(mod.get("label-font", 1) or 1))
            fmt = mod.get("format", "<label>")
            if "<label>" in fmt:
                w += self.w(fmt.replace("<label>", ""), bar, int(mod.get("format-font", 1) or 1))
            return w

        if typ == "internal/tray":
            tw = tray_width(bar, self.windows)
            spacing = parse_len(mod.get("tray-spacing", 0), self.ch(bar, 1))
            if tw is None:
                return TRAY_FALLBACK
            return tw + spacing + 8  # colchón: la bandeja re-incrusta iconos al reiniciar

        if typ == "internal/cpu":
            tmpl = mod.get("label", "%percentage%%")
            text = tmpl.replace("%percentage%", "00")
            return max(w, self.w(text, bar, int(mod.get("label-font", 1) or 1)))

        # tipos no contemplados: usar format/label literales
        for key in ("format", "label"):
            val = mod.get(key)
            if val and "<" not in val:
                return max(w, self.w(val, bar, int(mod.get(f"{key}-font", 1) or 1)))
        return w

    def _custom_text_width(self, mod: dict, bar: str) -> int:
        cands = []
        if mod.get("format"):
            cands.append((mod["format"], int(mod.get("format-font", 1) or 1)))
        if mod.get("label"):
            cands.append((mod["label"], int(mod.get("label-font", 1) or 1)))
        if not cands:
            return 0
        return max(self.w(t, bar, f) for t, f in cands)

    _mute_cache = (0.0, False)

    def _pulse_muted(self) -> bool:
        now = time.time()
        if now - Ctx._mute_cache[0] < 2.0:
            return Ctx._mute_cache[1]
        muted = False
        try:
            res = subprocess.run(
                ["pactl", "get-sink-mute", "@DEFAULT_SINK@"],
                capture_output=True, text=True, timeout=1,
            )
            muted = "yes" in res.stdout.lower()
        except (OSError, subprocess.SubprocessError):
            muted = False
        Ctx._mute_cache = (now, muted)
        return muted

    # -- barra ------------------------------------------------------------
    def bar_width(self, bar: str) -> int:
        sect = self.cfg.get(f"bar/{bar}", {})
        side = next(
            (s for s in ("left", "center", "right") if f"modules-{s}" in sect),
            "left",
        )
        modules = (sect.get(f"modules-{side}", "") or "").split()

        pad_l = parse_len(sect.get("padding-left", 0), self.ch(bar, 1))
        pad_r = parse_len(sect.get("padding-right", 0), self.ch(bar, 1))
        margin = parse_len(sect.get("module-margin", 0), self.ch(bar, 1))

        widths = [self.module_width(m, bar) for m in modules]
        visible = [x for x in widths if x > 0]
        total = pad_l + pad_r + sum(visible)
        if len(visible) > 1:
            total += 2 * margin * (len(visible) - 1)
        return int(round(total))


# --------------------------------------------------------------------------
# Cálculo del layout y escritura de dynamic.ini
# --------------------------------------------------------------------------
WARNINGS: list = []


def compute() -> dict:
    """{'left': (ancho, offset_x), ...} para todas las barras de config.ini."""
    global WARNINGS
    cfg = load_config()
    windows = bar_windows()
    ctx = Ctx(cfg, windows, ExecCache())
    WARNINGS = list(ctx.warnings)
    bars = sorted(
        s.split("/", 1)[1] for s in cfg if s.startswith("bar/") and "modules-" in str(cfg[s])
    )
    screen_w, _ = screen_size()

    widths = {bar: max(MIN_BAR, ctx.bar_width(bar)) for bar in bars}

    # Tope: que las barras no se solapen, dejando MIN_GAP entre ellas
    budget = screen_w - 2 * EDGE - MIN_GAP * max(0, len(bars) - 1)
    overflow = sum(widths.values()) - budget
    while overflow > 0:
        candidates = {b: w for b, w in widths.items() if w > MIN_BAR}
        if not candidates:
            break
        biggest = max(candidates, key=lambda k: candidates[k])
        take = min(overflow, widths[biggest] - MIN_BAR)
        widths[biggest] -= take
        overflow -= take

    # Layout anclado: left pegada a la izquierda, center centrada, right a la derecha
    result = {}
    for bar, w in widths.items():
        if bar == "right":
            x = screen_w - EDGE - w
        elif bar == "center":
            x = (screen_w - w) // 2
        else:
            x = EDGE
        x = max(0, min(x, screen_w - w))
        result[bar] = (w, x)
    return result


def render_dynamic(layout: dict) -> str:
    lines = [
        "; AUTOGENERADO por ~/.config/polybar/scripts/autowidth.py",
        "; No editar a mano: se recalcula segun el contenido de cada barra.",
        "",
    ]
    for bar in ("left", "center", "right"):
        if bar not in layout:
            continue
        w, x = layout[bar]
        lines += [f"[bar/{bar}]", f"width = {w}px", f"offset-x = {int(x)}", ""]
    return "\n".join(lines).rstrip() + "\n"


def write_dynamic(layout: dict) -> bool:
    content = render_dynamic(layout)
    try:
        if DYNAMIC_FILE.is_file() and DYNAMIC_FILE.read_text() == content:
            return False
        # nombre único por proceso: evita que dos escritores simultáneos
        # (watcher + launch.sh --update) se pisen y dejen dynamic.ini a medias
        # -> polybar fallaría con 'Duplicate key name "width"'
        tmp = DYNAMIC_FILE.with_name(f".dynamic.{os.getpid()}.ini.tmp")
        tmp.write_text(content)
        tmp.replace(DYNAMIC_FILE)
        return True
    except OSError as exc:
        log(f"no pude escribir {DYNAMIC_FILE}: {exc}")
        return False


def restart_bar(pid: str) -> bool:
    out = sh(["polybar-msg", "-p", pid, "cmd", "restart"], timeout=5)
    return "Successfully" in out or "success" in out.lower()


def find_pids() -> dict:
    """{'left': '723953', ...} de los procesos polybar en marcha."""
    pids = {}
    for entry in Path("/proc").iterdir():
        if not entry.name.isdigit():
            continue
        try:
            raw = (entry / "cmdline").read_bytes().split(b"\0")
        except OSError:
            continue
        args = [a.decode("utf-8", "replace") for a in raw if a]
        if len(args) >= 2 and os.path.basename(args[0]) == "polybar":
            pids.setdefault(args[1], entry.name)
    return pids


# --------------------------------------------------------------------------
# Modos
# --------------------------------------------------------------------------
def show(layout: dict) -> None:
    print(f"{'barra':<8}{'ancho':>8}{'offset-x':>10}   módulos")
    for bar, (w, x) in layout.items():
        print(f"{bar:<8}{w:>7}px{x:>10}px")
    for msg in WARNINGS:
        print(f"  aviso: {msg}")


def do_watch() -> int:
    # una sola instancia
    fh = LOCK_FILE.open("w")
    try:
        fcntl.flock(fh, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        print("watcher ya en marcha")
        return 0

    log(f"inicio (intervalo={INTERVAL}s umbral={THRESHOLD}px crecer>={GROW}px)")
    last_restart = 0.0
    while True:
        try:
            layout = compute()
            write_dynamic(layout)
            pids = find_pids()
            todo = []
            for bar, (w, x) in layout.items():
                pid = pids.get(bar)
                if not pid:
                    continue
                geo = None
                win = bar_windows().get(bar)
                if win:
                    geo = window_geometry(win)
                if not geo:
                    continue
                aw, ax = geo[2], geo[0]
                # asimétrico: si el texto NO cabe (hay que crecer) basta 1 carácter
                # de holgura; si sobra espacio (encoger) esperamos a THRESHOLD
                # para no parpadear con cambios pequeños del texto
                crece = (w - aw) >= GROW
                encoge = (aw - w) >= THRESHOLD
                se_mueve = abs(ax - x) >= THRESHOLD
                if crece or encoge or se_mueve:
                    todo.append((bar, pid, (aw, ax), (w, x)))
                elif DEBUG:
                    log(f"sin cambio {bar}: barra={aw}@{ax} deseado={w}@{x}")

            if DEBUG:
                log(f"pasada: barras_pendientes={[t[0] for t in todo]}")
            if todo and time.time() - last_restart >= COOLDOWN:
                for bar, pid, actual, wanted in todo:
                    if restart_bar(pid):
                        log(
                            f"reinicio {bar}: {actual[0]}@{actual[1]} -> "
                            f"{wanted[0]}@{wanted[1]}"
                        )
                    else:
                        log(f"no pude reiniciar {bar} (pid {pid})")
                last_restart = time.time()
                time.sleep(2.0)  # dejar que las barras repinten
        except Exception as exc:  # el daemon no debe morirse
            log(f"error: {exc!r}")
        time.sleep(INTERVAL)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--show", action="store_true", help="imprimir el cálculo")
    g.add_argument("--update", action="store_true", help="recalcular y escribir dynamic.ini")
    g.add_argument("--watch", action="store_true", help="vigilar y reiniciar barras")
    args = ap.parse_args()

    if args.watch:
        return do_watch()
    layout = compute()
    if args.update:
        changed = write_dynamic(layout)
        show(layout)
        print("dynamic.ini actualizado" if changed else "dynamic.ini sin cambios")
        return 0
    show(layout)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
