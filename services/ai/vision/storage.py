
"""Store the prototype's one-template identities using Windows DPAPI."""

import ctypes
from ctypes import wintypes
from contextlib import closing, contextmanager
from dataclasses import dataclass, field
from pathlib import Path
from datetime import datetime, timezone
import sqlite3
import unicodedata
from uuid import uuid4

import numpy as np

from .config import DATA_DIRECTORY, DUPLICATE_THRESHOLD
from .embeddings import compare_embeddings, normalize_embedding
from .model_loader import SFACE


class _Blob(ctypes.Structure):
    _fields_ = [("size", wintypes.DWORD), ("data", ctypes.c_void_p)]


def _dpapi(payload: bytes, *, decrypt: bool = False) -> bytes:
    """Encrypt or decrypt for the current Windows user, without UI prompts."""
    if not hasattr(ctypes, "WinDLL"):
        raise RuntimeError("Live template storage requires Windows DPAPI.")
    library = ctypes.WinDLL("crypt32", use_last_error=True)
    operation = library.CryptUnprotectData if decrypt else library.CryptProtectData
    operation.argtypes = [
        ctypes.POINTER(_Blob), ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p,
        ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(_Blob),
    ]
    operation.restype = wintypes.BOOL
    source_bytes = ctypes.create_string_buffer(payload)
    source = _Blob(len(payload), ctypes.addressof(source_bytes))
    result = _Blob()
    if not operation(ctypes.byref(source), None, None, None, None, 1, ctypes.byref(result)):
        raise ctypes.WinError(ctypes.get_last_error())
    free = ctypes.WinDLL("kernel32").LocalFree
    free.argtypes = [ctypes.c_void_p]
    free.restype = ctypes.c_void_p
    try:
        return ctypes.string_at(result.data, result.size)
    finally:
        free(result.data)


@dataclass(frozen=True)
class Person:
    person_id: str
    name: str
    role: str
    enrolled_at: str


@dataclass(frozen=True)
class Template:
    person: Person
    embedding: np.ndarray = field(repr=False, compare=False)


class FaceStore:
    """Persist encrypted embeddings with stable IDs and transactional enrollment."""

    def __init__(self, directory: Path = DATA_DIRECTORY):
        directory.mkdir(parents=True, exist_ok=True)
        self.path = directory / "face_vision.sqlite3"
        with closing(self._connect()) as db, db:
            db.execute("""
                CREATE TABLE IF NOT EXISTS people (
                    id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    name_key TEXT NOT NULL UNIQUE,
                    role TEXT NOT NULL CHECK(role IN ('admin', 'user')),
                    enrolled_at TEXT NOT NULL,
                    model_sha256 TEXT NOT NULL,
                    embedding BLOB NOT NULL
                )
            """)
            db.execute("CREATE UNIQUE INDEX IF NOT EXISTS one_admin ON people(role) WHERE role='admin'")

    def _connect(self) -> sqlite3.Connection:
        return sqlite3.connect(self.path)

    def list_people(self) -> tuple[Person, ...]:
        """List metadata without reading decrypted templates."""
        with closing(self._connect()) as db:
            return tuple(Person(*row) for row in db.execute(
                "SELECT id, name, role, enrolled_at FROM people ORDER BY name_key"
            ))

    def revoke(self, person_id: str) -> bool:
        with closing(self._connect()) as db, db:
            db.execute("PRAGMA secure_delete = ON")
            return db.execute("DELETE FROM people WHERE id=?", (person_id,)).rowcount == 1

    @contextmanager
    def authorized_for_dispatch(self, person_id: str):
        """Order revocation and the final command write across SQLite connections."""
        with closing(self._connect()) as db, db:
            db.execute("BEGIN IMMEDIATE")
            yield bool(db.execute("SELECT 1 FROM people WHERE id=?", (person_id,)).fetchone())

    def load_templates(self) -> tuple[Template, ...]:
        """Load and decrypt templates for matching in a local session."""
        with closing(self._connect()) as db:
            return self._load_templates(db)

    @contextmanager
    def watch_templates(self):
        """Provide fresh templates to a live reader, decrypting only after changes."""
        with closing(self._connect()) as db:
            version = None
            templates = ()

            def current():
                nonlocal version, templates
                latest = db.execute("PRAGMA data_version").fetchone()[0]
                if latest != version:
                    templates = self._load_templates(db)
                    version = latest
                return templates

            yield current

    @staticmethod
    def _load_templates(db: sqlite3.Connection) -> tuple[Template, ...]:
        templates = []
        for *person, version, encrypted in db.execute(
            "SELECT id, name, role, enrolled_at, model_sha256, embedding FROM people"
        ):
            if version != SFACE.checksum:
                raise ValueError("Stored templates use a different SFace version. Re-enrollment is required.")
            values = np.frombuffer(_dpapi(encrypted, decrypt=True), dtype="<f4")
            templates.append(Template(Person(*person), normalize_embedding(values)))
        return tuple(templates)

    def enroll(self, name: str, embedding: np.ndarray, *, consent: bool, admin: bool = False,
               require_primary: bool = True) -> Person:
        """Enroll a consenting participant after checking names and existing faces."""
        if consent is not True:
            raise ValueError("Explicit consent is required.")
        name = "Admin" if admin else unicodedata.normalize("NFKC", name).strip()
        if not 1 <= len(name) <= 80 or any(
            not (char.isalnum() or char in " '-.") for char in name
        ) or not any(char.isalnum() for char in name):
            raise ValueError("Enter a display name with letters or numbers.")
        name_key = name.casefold()
        if not admin and name_key in {"admin", "unknown", "inconclusive"}:
            raise ValueError("This display name is reserved.")
        vector = normalize_embedding(embedding)
        role = "admin" if admin else "user"
        person = Person(uuid4().hex, name, role, datetime.now(timezone.utc).isoformat())
        with closing(self._connect()) as db, db:
            # Serialize duplicate checks and the insert across concurrent enrollment sessions.
            db.execute("BEGIN IMMEDIATE")
            if db.execute("SELECT 1 FROM people WHERE name_key=?", (name_key,)).fetchone():
                raise ValueError("Admin is already registered." if admin else "Display name already exists.")
            if require_primary and not admin and not db.execute("SELECT 1 FROM people WHERE role='admin'").fetchone():
                raise ValueError("Enroll the primary Admin first.")
            for template in self._load_templates(db):
                if compare_embeddings(vector, template.embedding) >= DUPLICATE_THRESHOLD:
                    raise ValueError("This face is too similar to an existing enrollment.")
            encrypted = _dpapi(vector.astype("<f4").tobytes())
            db.execute(
                "INSERT INTO people VALUES (?, ?, ?, ?, ?, ?, ?)",
                (person.person_id, name, name_key, role, person.enrolled_at, SFACE.checksum, encrypted),
            )
        return person
