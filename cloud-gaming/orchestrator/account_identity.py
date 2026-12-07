"""Durable, one-survivor-per-account authentication for the Last Day cloud host.

The database lives under the orchestrator's private STATE directory, never in
Git or browser storage. Each account owns exactly one persistent player_id.
"""

import hashlib
import hmac
import os
import re
import secrets
import sqlite3
import time
from pathlib import Path

USERNAME = re.compile(r"[a-z0-9][a-z0-9_.-]{2,31}\Z")
SESSION_LIFETIME = 30 * 24 * 3600


class AccountError(ValueError):
    pass


class AccountStore:
    def __init__(self, path):
        self.path = Path(path)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        with self._connect() as db:
            db.executescript("""
                CREATE TABLE IF NOT EXISTS accounts (
                    player_id TEXT PRIMARY KEY,
                    username TEXT NOT NULL UNIQUE,
                    salt BLOB NOT NULL,
                    password_hash BLOB NOT NULL,
                    created_at INTEGER NOT NULL
                );
                CREATE TABLE IF NOT EXISTS logins (
                    token_hash TEXT PRIMARY KEY,
                    player_id TEXT NOT NULL REFERENCES accounts(player_id),
                    expires_at INTEGER NOT NULL
                );
                CREATE INDEX IF NOT EXISTS logins_player_id ON logins(player_id);
            """)
        os.chmod(self.path, 0o600)

    def _connect(self):
        db = sqlite3.connect(self.path, timeout=10)
        db.execute("PRAGMA busy_timeout=10000")
        db.execute("PRAGMA foreign_keys=ON")
        return db

    @staticmethod
    def normalize_username(username):
        username = str(username).strip().lower()
        if not USERNAME.fullmatch(username):
            raise AccountError("El usuario debe tener entre 3 y 32 caracteres: letras, numeros, punto, guion o guion bajo.")
        return username

    @staticmethod
    def password_digest(password, salt):
        return hashlib.scrypt(password.encode("utf-8"), salt=salt, n=2**14, r=8, p=1, dklen=32)

    def register(self, username, password, player_id):
        username = self.normalize_username(username)
        if not isinstance(password, str) or not 12 <= len(password) <= 128:
            raise AccountError("La contrasena debe tener entre 12 y 128 caracteres.")
        if not re.fullmatch(r"[0-9a-f]{24}", player_id or ""):
            raise AccountError("Identidad de superviviente invalida.")
        salt = secrets.token_bytes(16)
        hashed = self.password_digest(password, salt)
        try:
            with self._connect() as db:
                db.execute("INSERT INTO accounts VALUES (?, ?, ?, ?, ?)",
                           (player_id, username, salt, hashed, int(time.time())))
        except sqlite3.IntegrityError:
            raise AccountError("El usuario o el superviviente ya estan vinculados a una cuenta.") from None
        return {"player_id": player_id, "username": username}

    def account_for_player(self, player_id):
        if not player_id:
            return None
        with self._connect() as db:
            row = db.execute("SELECT player_id, username FROM accounts WHERE player_id=?", (player_id,)).fetchone()
        return {"player_id": row[0], "username": row[1]} if row else None

    def login(self, username, password):
        try:
            username = self.normalize_username(username)
        except AccountError:
            username = ""
        with self._connect() as db:
            row = db.execute("SELECT player_id, username, salt, password_hash FROM accounts WHERE username=?",
                             (username,)).fetchone()
        salt = row[2] if row else b"\x00" * 16
        expected = row[3] if row else b"\x00" * 32
        actual = self.password_digest(password if isinstance(password, str) and len(password) <= 128 else "", salt)
        if not row or not hmac.compare_digest(actual, expected):
            return None
        return {"player_id": row[0], "username": row[1]}

    @staticmethod
    def _token_hash(token):
        return hashlib.sha256(token.encode("ascii")).hexdigest()

    def issue_login(self, player_id):
        token = secrets.token_urlsafe(32)
        with self._connect() as db:
            db.execute("INSERT INTO logins VALUES (?,?,?)",
                       (self._token_hash(token), player_id, int(time.time()) + SESSION_LIFETIME))
        return token

    def authenticated(self, token):
        if not token or len(token) > 160 or not token.isascii():
            return None
        with self._connect() as db:
            row = db.execute("""SELECT accounts.player_id, accounts.username FROM logins
                 JOIN accounts ON accounts.player_id=logins.player_id
                 WHERE logins.token_hash=? AND logins.expires_at>?""",
                 (self._token_hash(token), int(time.time()))).fetchone()
        return {"player_id": row[0], "username": row[1]} if row else None

    def revoke_login(self, token):
        if token and len(token) <= 160 and token.isascii():
            with self._connect() as db:
                db.execute("DELETE FROM logins WHERE token_hash=?", (self._token_hash(token),))

    def prune_logins(self):
        with self._connect() as db:
            db.execute("DELETE FROM logins WHERE expires_at<=?", (int(time.time()),))
