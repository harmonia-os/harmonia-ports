import sys

path = sys.argv[1]
with open(path, "rb") as f:
    data = f.read()
while len(data) >= 512 and data[-512:] == b"\x00" * 512:
    data = data[:-512]
with open(path, "wb") as f:
    f.write(data)
