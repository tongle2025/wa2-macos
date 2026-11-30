from pathlib import Path

_orig_write_text = Path.write_text

def _compat_write_text(self, data, encoding=None, errors=None, newline=None):
    with self.open("w", encoding=encoding, errors=errors, newline=newline) as f:
        return f.write(data)

Path.write_text = _compat_write_text
