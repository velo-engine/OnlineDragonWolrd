#!/usr/bin/env python3
"""Tạo toàn bộ asset của game bằng dịch vụ MOSS. Chạy lại được: bước nào xong thì bỏ qua (art_raw/state.json).

  python3 tools/moss/gen_assets.py              # tất cả
  python3 tools/moss/gen_assets.py --only dragon_fire,wolf
  python3 tools/moss/gen_assets.py --list

Nhân vật 3D: ảnh tham chiếu (T-pose) -> mesh -> texture -> auto-rig kiểu Mixamo -> animation (idle, walk, run,
punch, jump) -> client/assets/models/<tên>.glb
Prop 3D (cây, đá): ảnh -> mesh -> texture.
Ảnh 2D: icon kỹ năng, nền menu, bầu trời toàn cảnh (skybox), texture địa hình -> client/assets/textures|ui/.
"""
import argparse, json, pathlib, shutil, subprocess, sys, threading, traceback
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import moss  # noqa: E402

ROOT = moss.ROOT
RAW = ROOT / "art_raw"
ASSETS = ROOT / "client" / "assets"
STATE_FILE = RAW / "state.json"
LOCK = threading.Lock()

CHAR_STYLE = ("standing upright on two legs, T-pose with both arms stretched straight out horizontally, legs slightly apart, "
              "full body, front view, symmetrical, cute chibi proportions, big head, 3D game character, stylized hand-painted "
              "texture, smooth clay render, plain white background, no shadow")
PROP_STYLE = "single object, full view, centered, stylized low poly 3D game asset, hand-painted texture, plain white background"
NEG = "text, watermark, multiple characters, cropped, ground, scenery"

ANIMS = ["idle", "walk", "run", "punch", "jump"]

# triangle budget per model for mobile (texture 512px JPEG); the full MOSS models stay in art_raw/models
TRIS = {"boss_wolfking": 4000, "dragon_fire": 3000, "dragon_frost": 3000, "dragon_leaf": 3000,
        "tree": 800, "pine": 800, "rock": 400, "mushroom": 600,
        "house_red": 2000, "house_blue": 2000, "blacksmith": 2000, "tavern": 2500, "market_stall": 1200,
        "well": 1000, "shrine": 1200, "torch": 300, "fence": 300, "signpost": 300}
TRIS_MONSTER = 2000
BLENDER = shutil.which("blender") or "/Applications/Blender.app/Contents/MacOS/Blender"


def install_model(name, glb):
    """Keep the full model in art_raw/models and put a decimated one (TRIS budget, 512px JPEG) in the game."""
    raw = RAW / "models" / f"{name}.glb"
    raw.parent.mkdir(parents=True, exist_ok=True)
    raw.write_bytes(glb)
    optimize(name)


def optimize(name):
    raw = RAW / "models" / f"{name}.glb"
    out = ASSETS / "models" / f"{name}.glb"
    out.parent.mkdir(parents=True, exist_ok=True)
    tris = TRIS.get(name, TRIS_MONSTER)
    r = subprocess.run([BLENDER, "-b", "-P", str(ROOT / "tools/moss/optimize_glb.py"), "--", str(raw), str(out),
                        "--tris", str(tris), "--tex", "512"], capture_output=True, text=True)
    line = [l for l in r.stdout.splitlines() if l.startswith("[optimize]")]
    if r.returncode != 0 or not line or not out.exists():
        shutil.copyfile(raw, out)  # Blender missing or failed: ship the full model
        log(name, f"không tối ưu được, dùng model gốc: {r.stderr[-300:]}")
    else:
        log(name, line[0])

CHARS = {
    "dragon_fire": "a baby red fire dragon with small orange wings, cream belly, tiny horns and a flame-tipped tail",
    "dragon_frost": "a baby ice-blue frost dragon with small crystal wings, white belly, icy horns and a snowflake tail tip",
    "dragon_leaf": "a baby green forest dragon with leaf-shaped wings, yellow belly, little wooden horns and a leaf tail tip",
    "spider": "a purple spider monster with six eyes, two arms and four small extra spider legs on its back, fangs",
    "sheep": "a fluffy white sheep monster with curly wool, black face and small curved horns",
    "wolf": "a gray wolf warrior monster with sharp claws, bushy tail and angry yellow eyes",
    "bee": "a yellow and black striped bee monster with transparent wings, antennae and a stinger",
    "boar": "a brown wild boar brute monster with big tusks and a spiky mane",
    "boss_wolfking": "a huge armored werewolf king boss with a golden crown, dark fur, glowing red eyes, spiked shoulder armor",
}
PROPS = {
    "tree": "a round fluffy fantasy tree with a thick brown trunk and bright green leafy crown",
    "pine": "a tall fantasy pine tree with dark green layered branches",
    "rock": "a mossy gray boulder rock",
    "mushroom": "a giant red mushroom with white spots",
}
BUILD_STYLE = ("single building only, whole building visible, three-quarter front view from slightly above, cute chunky "
               "fantasy village style, stylized low poly 3D game asset, hand-painted texture, plain white background")
# công trình trong làng (prop tĩnh, cùng pipeline với PROPS)
VILLAGE = {
    "house_red": "a cozy round fantasy cottage with cream plaster walls, wooden beams, a red tiled cone roof and a wooden door",
    "house_blue": "a small two-story fantasy timber house with stone base, blue shingle roof, chimney and round windows",
    "blacksmith": "a fantasy blacksmith forge hut with a stone chimney, open front, anvil and glowing furnace, slate roof",
    "tavern": "a fantasy village tavern inn with stone ground floor, timber upper floor, green roof and a hanging sign board without text",
    "market_stall": "a wooden fantasy market stall with a striped red and white cloth canopy and crates of fruit",
    "well": "a round stone village well with a small wooden roof, rope and bucket",
    "shrine": "a round carved stone altar pedestal with glowing purple runes, three steps, empty top",
    "torch": "a wooden standing torch post with an iron fire basket on top, no fire",
    "fence": "a short straight section of rustic wooden village fence with two posts",
    "signpost": "a wooden signpost with three blank arrow boards pointing different directions",
}
# small props of the village: the building style turns them into houses
VILLAGE_SMALL = {"torch", "fence", "signpost"}
# tên: (prompt, w, h, thư mục đích, tách nền?)
IMAGES = {
    "icon_claw": ("game skill icon, three glowing orange claw slash marks, dark round badge, vibrant, centered", 512, 512, "ui", False),
    "icon_fireball": ("game skill icon, a blazing fireball with flames, dark round badge, vibrant, centered", 512, 512, "ui", False),
    "icon_barrage": ("game skill icon, a stream of many small glowing magic bullets flying forward, dark round badge, vibrant, centered", 512, 512, "ui", False),
    "menu_bg": ("scenery painting only: a lush fantasy valley where baby dragons live, floating grassy islands, "
                "waterfalls, flowers, sunrise sky, a small cute baby dragon resting on a rock, vertical composition, "
                "painterly, vibrant, empty sky area at the top, clean image without any writing", 576, 1024, "ui", False),
    "sky_pano": ("equirectangular 360 degree panorama of a bright fantasy sky, soft fluffy white clouds, blue sky gradient, "
                 "distant misty mountains on the horizon line, seamless, no ground", 2048, 1024, "textures", False),
    "tex_grass": ("seamless tileable top-down texture of lush stylized green grass, hand-painted game texture, even lighting", 512, 512, "textures", False),
    "tex_dirt": ("seamless tileable top-down texture of brown dirt path with small pebbles, hand-painted game texture, even lighting", 512, 512, "textures", False),
    "tex_rock": ("seamless tileable top-down texture of gray stone cliff rock, hand-painted game texture, even lighting", 512, 512, "textures", False),
    "tex_sand": ("seamless tileable top-down texture of warm yellow sand, hand-painted game texture, even lighting", 512, 512, "textures", False),
}


def load_state():
    return json.loads(STATE_FILE.read_text()) if STATE_FILE.exists() else {}


STATE = load_state()


def save(name, key, value):
    with LOCK:
        STATE.setdefault(name, {})[key] = value
        RAW.mkdir(parents=True, exist_ok=True)
        STATE_FILE.write_text(json.dumps(STATE, indent=1))


def log(name, msg):
    with LOCK:
        print(f"[{name}] {msg}", flush=True)


def ref_image(name, prompt, seed):
    s = STATE.get(name, {})
    if "image_task" in s:
        return s["image_task"]
    st, png = moss.image(prompt, 1024, 1024, seed=seed, negative=NEG)
    (RAW / f"{name}_ref.png").write_bytes(png)
    save(name, "image_task", moss.task_id(st))
    log(name, "ảnh tham chiếu xong")
    return moss.task_id(st)


def step(name, key, fn):
    s = STATE.get(name, {})
    if key in s:
        return s[key]
    st = fn()
    save(name, key, moss.task_id(st))
    save(name, key + "_file", moss.model_name(st))
    log(name, f"{key} xong ({st.get('duration_seconds') or '?'}s)")
    return moss.task_id(st)


def build_char(name, desc, seed=11):
    img = ref_image(name, f"{desc}, {CHAR_STYLE}", seed)
    try:
        png = moss.remove_bg(source_task_id=img, crop=True, padding=8)
        (ASSETS / "ui").mkdir(parents=True, exist_ok=True)
        (ASSETS / "ui" / f"portrait_{name}.png").write_bytes(png)
    except Exception as e:  # chân dung chỉ để trang trí
        log(name, f"không tách nền được: {e}")
    m = step(name, "model", lambda: moss.model_from_image(img, seed=seed, faces=12000))
    t = step(name, "texture", lambda: moss.texture(m, 1024))
    r = step(name, "rig", lambda: moss.rig(t))
    a = step(name, "animate", lambda: moss.animate(r, ANIMS, in_place=True))
    install_model(name, moss.model_file({"model_filename": STATE[name]["animate_file"]}))
    log(name, f"=> client/assets/models/{name}.glb")


def build_prop(name, desc, seed=5, style=PROP_STYLE):
    img = ref_image(name, f"{desc}, {style}", seed)
    m = step(name, "model", lambda: moss.model_from_image(img, seed=seed, faces=4000))
    t = step(name, "texture", lambda: moss.texture(m, 1024))
    install_model(name, moss.model_file({"model_filename": STATE[name]["texture_file"]}))
    log(name, f"=> client/assets/models/{name}.glb")


NEG_TEXT = ("text, letters, words, title, logo, typography, caption, watermark, signature, chinese characters, "
            "kanji, symbols, banner, label")


def build_image(name, spec):
    prompt, w, h, folder, cut = spec
    out = ASSETS / folder / f"{name}.png"
    if out.exists():
        return
    st, png = moss.image(prompt, w, h, seed=3, negative=NEG_TEXT)
    if cut:
        png = moss.remove_bg(source_task_id=moss.task_id(st), crop=True, padding=4)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(png)
    log(name, f"=> {out.relative_to(ROOT)}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--workers", type=int, default=6)
    ap.add_argument("--optimize", action="store_true", help="chỉ tối ưu lại các model đã tải (art_raw/models)")
    a = ap.parse_args()
    if a.optimize:
        for raw in sorted((RAW / "models").glob("*.glb")):
            if not a.only or raw.stem in a.only.split(","):
                optimize(raw.stem)
        return
    only = [x for x in a.only.split(",") if x]
    jobs = [(n, build_char, d) for n, d in CHARS.items()] + [(n, build_prop, d) for n, d in PROPS.items()] + \
           [(n, lambda n, d: build_prop(n, d, style=PROP_STYLE if n in VILLAGE_SMALL else BUILD_STYLE), d)
            for n, d in VILLAGE.items()] + \
           [(n, build_image, s) for n, s in IMAGES.items()]
    jobs = [j for j in jobs if not only or j[0] in only]
    if a.list:
        for n, fn, d in jobs:
            print(n, fn.__name__, STATE.get(n, {}).keys())
        return
    if not moss.KEY:
        sys.exit("Thiếu MOSS_API_KEY (.env)")
    RAW.mkdir(parents=True, exist_ok=True)

    def run(job):
        n, fn, d = job
        try:
            fn(n, d)
        except Exception:
            log(n, "LỖI\n" + traceback.format_exc())

    with ThreadPoolExecutor(a.workers) as ex:
        list(ex.map(run, jobs))


if __name__ == "__main__":
    main()
