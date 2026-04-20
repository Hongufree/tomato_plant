import os
import threading
from pathlib import Path

import torch
from flask import Flask, jsonify, request
from transformers import AutoModel, AutoTokenizer


MODEL_DIR = Path(__file__).resolve().parent
HOST = os.environ.get("MODEL_SERVICE_HOST", "0.0.0.0")
PORT = int(os.environ.get("MODEL_SERVICE_PORT", "8000"))
MAX_NEW_TOKENS = int(os.environ.get("MODEL_MAX_NEW_TOKENS", "512"))
PRELOAD_ON_START = os.environ.get("MODEL_PRELOAD_ON_START", "1") == "1"

app = Flask(__name__)
_init_lock = threading.Lock()
_chat_lock = threading.Lock()
_tokenizer = None
_model = None
_model_error = None


def _resolve_device() -> str:
    forced = os.environ.get("MODEL_DEVICE", "").strip().lower()
    if forced in {"cpu", "cuda"}:
        if forced == "cuda" and not torch.cuda.is_available():
            return "cpu"
        return forced
    return "cuda" if torch.cuda.is_available() else "cpu"


def _load_model_once():
    global _tokenizer, _model, _model_error
    if _tokenizer is not None and _model is not None:
        return
    if _model_error is not None:
        raise RuntimeError(_model_error)

    with _init_lock:
        if _tokenizer is not None and _model is not None:
            return
        try:
            device = _resolve_device()
            _tokenizer = AutoTokenizer.from_pretrained(
                str(MODEL_DIR),
                trust_remote_code=True,
            )
            model = AutoModel.from_pretrained(
                str(MODEL_DIR),
                trust_remote_code=True,
            )
            if device == "cuda":
                model = model.half().cuda()
            else:
                model = model.float().cpu()
            _model = model.eval()
        except Exception as ex:
            _model_error = f"Model load failed: {ex}"
            raise


def _chat(prompt: str) -> str:
    _load_model_once()
    with _chat_lock:
        with torch.no_grad():
            if hasattr(_model, "chat"):
                response, _ = _model.chat(_tokenizer, prompt, history=[])
                return response or ""

            inputs = _tokenizer(prompt, return_tensors="pt")
            device = next(_model.parameters()).device
            inputs = {k: v.to(device) for k, v in inputs.items()}
            output_ids = _model.generate(**inputs, max_new_tokens=MAX_NEW_TOKENS)
            generated_ids = output_ids[0][inputs["input_ids"].shape[-1]:]
            return _tokenizer.decode(generated_ids, skip_special_tokens=True).strip()


@app.get("/health")
def health():
    if _model is not None:
        device = next(_model.parameters()).device.type
        return jsonify({"status": "ok", "device": device})
    if _model_error is not None:
        return jsonify({"status": "error", "message": _model_error}), 500
    return jsonify({"status": "loading"}), 503


@app.get("/generate")
def generate():
    prompt = request.args.get("prompt", "", type=str).strip()
    if not prompt:
        return jsonify({"generated_text": "", "error": "prompt is required"}), 400
    try:
        text = _chat(prompt)
        return jsonify({"generated_text": text})
    except Exception as ex:
        return jsonify({"generated_text": "", "error": str(ex)}), 500


if __name__ == "__main__":
    print(f"Loading model from: {MODEL_DIR}")
    print(f"Serving on http://{HOST}:{PORT}")
    if PRELOAD_ON_START:
        def _preload():
            try:
                print("Preloading model in background, this can take a few minutes...")
                _load_model_once()
                device = next(_model.parameters()).device.type
                print(f"Model ready on device: {device}")
            except Exception as ex:
                print(f"Model preload failed: {ex}")

        threading.Thread(target=_preload, daemon=True).start()
    app.run(host=HOST, port=PORT)
