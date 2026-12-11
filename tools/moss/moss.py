"""Client nhỏ cho dịch vụ MOSS (https://ai-images.vinazon.vn/docs): ảnh, tách nền, mô hình 3D (model -> texture -> rig -> animate).

Key đọc từ biến môi trường MOSS_API_KEY hoặc file .env ở gốc dự án."""
import urllib.parse
import json, os, time, urllib.request, urllib.error, uuid, pathlib

ROOT = pathlib.Path(__file__).resolve().parents[2]


def _load_env():
    env = ROOT / ".env"
    if env.exists():
        for line in env.read_text().splitlines():
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, v = line.split("=", 1)
                os.environ.setdefault(k.strip(), v.strip())


_load_env()
BASE = os.environ.get("MOSS_BASE_URL", "https://ai-images.vinazon.vn").rstrip("/")
KEY = os.environ.get("MOSS_API_KEY", "")
DONE = ("completed", "done", "success")
FAILED = ("failed", "error", "cancelled")


def _req(method, path, data=None, headers=None, timeout=900):
    h = {"X-API-Key": KEY, "User-Agent": "dragon-world-tools/1.0", "Accept": "application/json"}
    h.update(headers or {})
    r = urllib.request.Request(BASE + path, data=data, method=method, headers=h)
    for attempt in range(5):
        try:
            with urllib.request.urlopen(r, timeout=timeout) as resp:
                return resp.read()
        except urllib.error.HTTPError as e:
            body = e.read().decode(errors="replace")
            if e.code >= 500 and attempt < 4:
                time.sleep(5)
                continue
            raise RuntimeError(f"{method} {path}: HTTP {e.code} {body[:400]}")
        except (urllib.error.URLError, TimeoutError) as e:
            if attempt < 4:
                time.sleep(5)
                continue
            raise


def jreq(method, path, body=None, timeout=900):
    data = json.dumps(body).encode() if body is not None else None
    return json.loads(_req(method, path, data, {"Content-Type": "application/json"} if data else None, timeout))


def multipart(path, fields, files=None, timeout=900):
    b = uuid.uuid4().hex
    out = bytearray()
    for k, v in fields.items():
        vals = v if isinstance(v, list) else [v]
        for one in vals:
            out += f"--{b}\r\nContent-Disposition: form-data; name=\"{k}\"\r\n\r\n{one}\r\n".encode()
    for k, (fname, blob) in (files or {}).items():
        out += f"--{b}\r\nContent-Disposition: form-data; name=\"{k}\"; filename=\"{fname}\"\r\nContent-Type: image/png\r\n\r\n".encode()
        out += blob + b"\r\n"
    out += f"--{b}--\r\n".encode()
    return _req("POST", path, bytes(out), {"Content-Type": f"multipart/form-data; boundary={b}"}, timeout)


def poll(kind, task_id, every=4, limit=3600):
    t0 = time.time()
    while True:
        st = jreq("GET", f"/api/{kind}/tasks/{task_id}")
        if st.get("status") in DONE:
            return st
        if st.get("status") in FAILED:
            raise RuntimeError(f"{kind} task {task_id} {st.get('status')}: {st.get('error_message')}")
        if time.time() - t0 > limit:
            raise TimeoutError(task_id)
        time.sleep(every)


def task_id(st):
    return st.get("task_id") or st.get("id")


# ---------- ảnh ----------

def image(prompt, width=1024, height=1024, seed=None, negative=""):
    st = jreq("POST", "/api/images/generate", {"prompt": prompt, "negative_prompt": negative,
                                               "width": width, "height": height, "seed": seed})
    st = poll("images", task_id(st))
    url = st.get("full_image_url") or st.get("image_url") or f"/api/images/file/{st['image_filename']}"
    if url.startswith(BASE):
        url = url[len(BASE):]
    return st, _req("GET", url)


def remove_bg(png=None, source_task_id=None, crop=True, padding=4):
    fields = {"crop": str(crop).lower(), "padding": str(padding)}
    files = {}
    if source_task_id:
        fields["source_task_id"] = source_task_id
    else:
        files["image"] = ("in.png", png)
    return multipart("/api/background/remove", fields, files)


# ---------- 3D ----------

def model_from_image(source_task_id, seed=None, faces=12000):
    f = {"source_task_id": source_task_id, "target_faces": str(faces)}
    if seed is not None:
        f["seed"] = str(seed)
    return poll("3d", task_id(json.loads(multipart("/api/3d/generate", f))))


def texture(tid, size=1024):
    return poll("3d", task_id(json.loads(multipart(f"/api/3d/tasks/{tid}/texture", {"texture_size": str(size)}))))


def rig(tid, front="+z"):
    guess = jreq("GET", f"/api/3d/tasks/{tid}/rig-guess?front={urllib.parse.quote(front)}")
    markers = guess.get("markers", guess)
    st = jreq("POST", f"/api/3d/tasks/{tid}/rig", {"markers": markers, "front": front})
    return poll("3d", task_id(st))


def animate(tid, presets, in_place=True):
    st = json.loads(multipart(f"/api/3d/tasks/{tid}/animate",
                              {"presets": presets, "in_place": str(in_place).lower(), "fps": "30"}))
    return poll("3d", task_id(st))


def model_name(st):
    """The GLB file name of a finished 3D task (the API gives it as model_url)."""
    if st.get("model_filename"):
        return st["model_filename"]
    url = st.get("model_url") or st.get("full_model_url") or ""
    if not url:
        raise RuntimeError(f"3D task {st.get('id')} has no model file")
    return url.rsplit("/", 1)[-1]


def model_file(st):
    return _req("GET", f"/api/3d/file/{model_name(st)}")
