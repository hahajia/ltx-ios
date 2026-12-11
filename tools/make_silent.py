import wave, struct, os, math
out = r"C:\Users\Administrator\Desktop\LTX-iOS\LTX\silent.wav"
os.makedirs(os.path.dirname(out), exist_ok=True)
rate = 8000
secs = 1.0
n = int(rate * secs)
with wave.open(out, "w") as w:
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(rate)
    frames = b"".join(struct.pack("<h", 0) for _ in range(n))
    w.writeframes(frames)
print("wrote", out, os.path.getsize(out), "bytes")