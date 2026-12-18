from __future__ import annotations

import hashlib
import hmac
import json
import secrets
import threading
import time
from collections import defaultdict, deque
from datetime import datetime, timedelta, timezone
from typing import Any

from mission_store import connect, utcnow

# Propostas de ação registradas a partir do Muse (modo Avançado).
# O Muse nunca executa nada sozinho: ele propõe, um humano com permissão
# de revisão aprova ou recusa, e só então a ação pode ser executada fora
# da bridge (pelo Muse/operador), que registra o resultado aqui.
# Toda transição gera um evento em copilot_audit (trilha imutável: apenas
# INSERT, sem UPDATE/DELETE de eventos).

PROPOSAL_STATUSES = {
    "pendente",
    "aprovada_para_execucao",
    "recusada",
    "executada",
    "falhou",
}

# Tipos de ação conhecidos. A lista é propositalmente curta: cada tipo novo
# precisa de escopo mínimo definido antes de entrar (ver
# docs/REESTRUTURACAO_DOIS_MODOS.md). Tipos fora da lista são recusados.
PROPOSAL_KINDS = {
    "criar_rascunho_noticia",
    "completar_publicacao",
    "sugerir_taxonomia",
    "auditoria_portal",
    "outra",
}

RISK_LEVELS = {"baixo", "medio", "alto"}

DECISIONS = {"aprovada_para_execucao", "recusada"}
RESULTS = {"executada", "falhou"}


def init_copilot_db() -> None:
    with connect() as conn:
        conn.executescript(
            """
            CREATE TABLE IF NOT EXISTS copilot_proposal (
                id INTEGER PRIMARY KEY,
                kind TEXT NOT NULL,
                title TEXT NOT NULL,
                description TEXT NOT NULL,
                payload_json TEXT NOT NULL DEFAULT '{}',
                payload_hash TEXT NOT NULL,
                risk TEXT NOT NULL DEFAULT 'baixo',
                status TEXT NOT NULL DEFAULT 'pendente',
                proposed_by TEXT NOT NULL,
                decided_by TEXT,
                decision_note TEXT,
                result_note TEXT,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL,
                decided_at TEXT,
                executed_at TEXT
            );

            CREATE TABLE IF NOT EXISTS copilot_audit (
                id INTEGER PRIMARY KEY,
                proposal_id INTEGER NOT NULL
                    REFERENCES copilot_proposal(id),
                actor TEXT NOT NULL,
                event_type TEXT NOT NULL,
                note TEXT,
                created_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS copilot_service_token (
                id INTEGER PRIMARY KEY,
                token_key TEXT NOT NULL UNIQUE,
                token_hash TEXT NOT NULL,
                name TEXT NOT NULL,
                scopes_json TEXT NOT NULL,
                created_by TEXT NOT NULL,
                created_at TEXT NOT NULL,
                expires_at TEXT NOT NULL,
                last_used_at TEXT,
                revoked_at TEXT,
                revoked_by TEXT
            );

            CREATE TABLE IF NOT EXISTS copilot_token_audit (
                id INTEGER PRIMARY KEY,
                token_id INTEGER REFERENCES copilot_service_token(id),
                actor TEXT NOT NULL,
                event_type TEXT NOT NULL,
                note TEXT,
                created_at TEXT NOT NULL
            );

            CREATE INDEX IF NOT EXISTS idx_copilot_proposal_status
                ON copilot_proposal(status);
            CREATE INDEX IF NOT EXISTS idx_copilot_audit_proposal
                ON copilot_audit(proposal_id, id);
            """
        )
        conn.commit()


def _payload_hash(payload: dict[str, Any]) -> str:
    canonical = json.dumps(payload, ensure_ascii=False, sort_keys=True)
    return hashlib.sha256(canonical.encode("utf-8")).hexdigest()


def _row_to_proposal(row: Any) -> dict[str, Any]:
    data = dict(row)
    try:
        data["payload"] = json.loads(data.pop("payload_json") or "{}")
    except (TypeError, ValueError):
        data["payload"] = {}
    return data


def _audit(conn: Any, proposal_id: int, actor: str, event: str, note: str | None) -> None:
    conn.execute(
        """
        INSERT INTO copilot_audit (proposal_id, actor, event_type, note, created_at)
        VALUES (?,?,?,?,?)
        """,
        (proposal_id, actor, event, note, utcnow()),
    )


def create_proposal(
    *,
    kind: str,
    title: str,
    description: str,
    payload: dict[str, Any] | None,
    risk: str,
    proposed_by: str,
) -> dict[str, Any]:
    init_copilot_db()
    if kind not in PROPOSAL_KINDS:
        raise ValueError("tipo de proposta desconhecido")
    if risk not in RISK_LEVELS:
        raise ValueError("nível de risco inválido")
    title = (title or "").strip()
    description = (description or "").strip()
    if len(title) < 3:
        raise ValueError("título é obrigatório")
    if not description:
        raise ValueError("descrição é obrigatória")
    payload = payload or {}
    if not isinstance(payload, dict):
        raise ValueError("payload deve ser um objeto")
    now = utcnow()
    with connect() as conn:
        cursor = conn.execute(
            """
            INSERT INTO copilot_proposal
              (kind,title,description,payload_json,payload_hash,risk,status,
               proposed_by,created_at,updated_at)
            VALUES (?,?,?,?,?,?,'pendente',?,?,?)
            """,
            (
                kind,
                title,
                description,
                json.dumps(payload, ensure_ascii=False),
                _payload_hash(payload),
                risk,
                proposed_by,
                now,
                now,
            ),
        )
        proposal_id = int(cursor.lastrowid)
        _audit(conn, proposal_id, proposed_by, "proposta_criada", None)
        conn.commit()
    return get_proposal(proposal_id) or {}


def get_proposal(proposal_id: int) -> dict[str, Any] | None:
    init_copilot_db()
    with connect() as conn:
        row = conn.execute(
            "SELECT * FROM copilot_proposal WHERE id=?", (int(proposal_id),)
        ).fetchone()
        if not row:
            return None
        data = _row_to_proposal(row)
        events = conn.execute(
            """
            SELECT id,actor,event_type,note,created_at
            FROM copilot_audit
            WHERE proposal_id=?
            ORDER BY id
            """,
            (int(proposal_id),),
        ).fetchall()
        data["events"] = [dict(item) for item in events]
        return data


def list_proposals(status: str | None = None, limit: int = 100) -> list[dict[str, Any]]:
    init_copilot_db()
    if status is not None and status not in PROPOSAL_STATUSES:
        raise ValueError("status inválido")
    limit = max(1, min(int(limit), 500))
    with connect() as conn:
        if status:
            rows = conn.execute(
                "SELECT * FROM copilot_proposal WHERE status=? ORDER BY id DESC LIMIT ?",
                (status, limit),
            ).fetchall()
        else:
            rows = conn.execute(
                "SELECT * FROM copilot_proposal ORDER BY id DESC LIMIT ?",
                (limit,),
            ).fetchall()
        return [_row_to_proposal(row) for row in rows]


def decide(
    proposal_id: int,
    *,
    actor: str,
    decision: str,
    note: str | None,
) -> dict[str, Any]:
    """Aprova ou recusa uma proposta pendente. Não executa nada."""
    init_copilot_db()
    if decision not in DECISIONS:
        raise ValueError("decisão inválida")
    if decision == "recusada" and not (note or "").strip():
        raise ValueError("Informe o motivo da recusa.")
    current = get_proposal(proposal_id)
    if not current:
        raise KeyError(proposal_id)
    if current["status"] != "pendente":
        raise ValueError("proposta já decidida")
    now = utcnow()
    with connect() as conn:
        conn.execute(
            """
            UPDATE copilot_proposal
            SET status=?, decided_by=?, decision_note=?,
                decided_at=?, updated_at=?
            WHERE id=?
            """,
            (decision, actor, (note or "").strip() or None, now, now, int(proposal_id)),
        )
        _audit(
            conn,
            int(proposal_id),
            actor,
            "aprovada" if decision == "aprovada_para_execucao" else "recusada",
            (note or "").strip() or None,
        )
        conn.commit()
    return get_proposal(proposal_id) or {}


def record_result(
    proposal_id: int,
    *,
    actor: str,
    result: str,
    note: str | None,
) -> dict[str, Any]:
    """Registra o desfecho de uma proposta aprovada, executada fora da bridge."""
    init_copilot_db()
    if result not in RESULTS:
        raise ValueError("resultado inválido")
    current = get_proposal(proposal_id)
    if not current:
        raise KeyError(proposal_id)
    if current["status"] != "aprovada_para_execucao":
        raise ValueError("só propostas aprovadas podem registrar resultado")
    now = utcnow()
    with connect() as conn:
        conn.execute(
            """
            UPDATE copilot_proposal
            SET status=?, result_note=?, executed_at=?, updated_at=?
            WHERE id=?
            """,
            (result, (note or "").strip() or None, now, now, int(proposal_id)),
        )
        _audit(conn, int(proposal_id), actor, result, (note or "").strip() or None)
        conn.commit()
    return get_proposal(proposal_id) or {}


def audit_trail(limit: int = 200) -> list[dict[str, Any]]:
    init_copilot_db()
    limit = max(1, min(int(limit), 1000))
    with connect() as conn:
        rows = conn.execute(
            """
            SELECT a.id, a.proposal_id, a.actor, a.event_type, a.note,
                   a.created_at, p.kind, p.title, p.status
            FROM copilot_audit a
            JOIN copilot_proposal p ON p.id = a.proposal_id
            ORDER BY a.id DESC
            LIMIT ?
            """,
            (limit,),
        ).fetchall()
        return [dict(row) for row in rows]



# ---------------------------------------------------------------------------
# Token de serviço do Muse (onda 3).
# O Muse registra propostas e resultados direto, sem sessão humana, mas
# nunca aprova nada: escopos fechados, expiração, revogação e auditoria.
# Só o hash SHA-256 do segredo é persistido; o segredo aparece uma vez.
# ---------------------------------------------------------------------------

SERVICE_TOKEN_PREFIX = "ncc_svc_"
SERVICE_SCOPES = {"proposals:create", "proposals:result"}
SERVICE_TOKEN_DEFAULT_DAYS = 90
SERVICE_TOKEN_MAX_DAYS = 365
SERVICE_RATE_LIMIT_PER_MINUTE = 60

_rate_lock = threading.Lock()
_rate_hits: dict[int, deque[float]] = defaultdict(deque)


class ServiceTokenError(Exception):
    """Token inválido/expirado/revogado (401) ou fora de escopo (403)."""

    def __init__(self, status_code: int, message: str):
        super().__init__(message)
        self.status_code = status_code
        self.message = message


def _token_hash(secret: str) -> str:
    return hashlib.sha256(secret.encode("utf-8")).hexdigest()


def _token_audit(conn, token_id, actor, event, note=None):
    conn.execute(
        "INSERT INTO copilot_token_audit (token_id,actor,event_type,note,created_at)"
        " VALUES (?,?,?,?,?)",
        (token_id, actor, event, note, utcnow()),
    )


def _row_to_token(row) -> dict[str, Any]:
    data = dict(row)
    data.pop("token_hash", None)
    data.pop("token_key", None)
    try:
        data["scopes"] = json.loads(data.pop("scopes_json") or "[]")
    except (TypeError, ValueError):
        data["scopes"] = []
    data["revoked"] = bool(data.get("revoked_at"))
    return data


def create_service_token(*, name, scopes, created_by, expires_days=None):
    init_copilot_db()
    name = (name or "").strip()
    if len(name) < 3:
        raise ValueError("nome do token é obrigatório")
    scopes = list(scopes or sorted(SERVICE_SCOPES))
    if not scopes or not set(scopes) <= SERVICE_SCOPES:
        raise ValueError("escopo de serviço inválido")
    days = SERVICE_TOKEN_DEFAULT_DAYS if expires_days is None else int(expires_days)
    if days < 1 or days > SERVICE_TOKEN_MAX_DAYS:
        raise ValueError("validade deve ser de 1 a 365 dias")
    now = datetime.now(timezone.utc)
    token_key = secrets.token_hex(6)
    secret = f"{SERVICE_TOKEN_PREFIX}{token_key}_{secrets.token_urlsafe(32)}"
    with connect() as conn:
        cursor = conn.execute(
            """
            INSERT INTO copilot_service_token
              (token_key,token_hash,name,scopes_json,created_by,created_at,expires_at)
            VALUES (?,?,?,?,?,?,?)
            """,
            (token_key, _token_hash(secret), name,
             json.dumps(sorted(set(scopes))), created_by,
             now.isoformat(), (now + timedelta(days=days)).isoformat()),
        )
        token_id = int(cursor.lastrowid)
        _token_audit(conn, token_id, created_by, "token_criado",
                     "escopos: " + ",".join(sorted(set(scopes))))
        conn.commit()
        row = conn.execute(
            "SELECT * FROM copilot_service_token WHERE id=?", (token_id,)
        ).fetchone()
    result = _row_to_token(row)
    result["secret"] = secret  # única vez que o segredo sai da bridge
    return result


def list_service_tokens() -> list[dict[str, Any]]:
    init_copilot_db()
    with connect() as conn:
        rows = conn.execute(
            "SELECT * FROM copilot_service_token ORDER BY id DESC"
        ).fetchall()
        return [_row_to_token(row) for row in rows]


def revoke_service_token(token_id: int, *, actor: str) -> dict[str, Any]:
    init_copilot_db()
    with connect() as conn:
        row = conn.execute(
            "SELECT * FROM copilot_service_token WHERE id=?", (int(token_id),)
        ).fetchone()
        if not row:
            raise KeyError(token_id)
        if row["revoked_at"]:
            raise ValueError("token já revogado")
        conn.execute(
            "UPDATE copilot_service_token SET revoked_at=?, revoked_by=? WHERE id=?",
            (utcnow(), actor, int(token_id)),
        )
        _token_audit(conn, int(token_id), actor, "token_revogado")
        conn.commit()
        row = conn.execute(
            "SELECT * FROM copilot_service_token WHERE id=?", (int(token_id),)
        ).fetchone()
    return _row_to_token(row)


def is_service_token(value: str | None) -> bool:
    return bool(value) and value.startswith(SERVICE_TOKEN_PREFIX)


def authenticate_service_token(secret: str, *, required_scope: str | None = None):
    """Valida o token e devolve metadados + ator. Levanta ServiceTokenError."""
    init_copilot_db()
    parts = (secret or "").split("_", 3)
    # ncc_svc_<key>_<segredo>
    if len(parts) != 4 or not parts[2]:
        raise ServiceTokenError(401, "Token de serviço inválido.")
    with connect() as conn:
        row = conn.execute(
            "SELECT * FROM copilot_service_token WHERE token_key=?", (parts[2],)
        ).fetchone()
        if not row or not hmac.compare_digest(row["token_hash"], _token_hash(secret)):
            raise ServiceTokenError(401, "Token de serviço inválido.")
        if row["revoked_at"]:
            raise ServiceTokenError(401, "Token de serviço revogado.")
        try:
            expires = datetime.fromisoformat(row["expires_at"])
        except ValueError:
            raise ServiceTokenError(401, "Token de serviço inválido.")
        if expires <= datetime.now(timezone.utc):
            raise ServiceTokenError(401, "Token de serviço expirado.")
        token = _row_to_token(row)
        if required_scope is not None and required_scope not in token["scopes"]:
            _token_audit(conn, token["id"], f"muse (serviço: {token['name']})",
                         "token_escopo_negado", required_scope)
            conn.commit()
            raise ServiceTokenError(
                403, "Token de serviço sem escopo para esta ação.")
        # Rate limit simples por token (janela móvel de 60s, em memória).
        now_mono = time.monotonic()
        with _rate_lock:
            hits = _rate_hits[token["id"]]
            while hits and now_mono - hits[0] >= 60:
                hits.popleft()
            if len(hits) >= SERVICE_RATE_LIMIT_PER_MINUTE:
                raise ServiceTokenError(
                    429, "Limite de requisições do token atingido; tente em instantes.")
            hits.append(now_mono)
        actor = f"muse (serviço: {token['name']})"
        conn.execute(
            "UPDATE copilot_service_token SET last_used_at=? WHERE id=?",
            (utcnow(), token["id"]),
        )
        _token_audit(conn, token["id"], actor, "token_usado", required_scope)
        conn.commit()
    token["actor"] = actor
    return token


def service_token_audit(limit: int = 200) -> list[dict[str, Any]]:
    init_copilot_db()
    limit = max(1, min(int(limit), 1000))
    with connect() as conn:
        rows = conn.execute(
            """
            SELECT a.id, a.token_id, a.actor, a.event_type, a.note, a.created_at,
                   t.name AS token_name
            FROM copilot_token_audit a
            LEFT JOIN copilot_service_token t ON t.id = a.token_id
            ORDER BY a.id DESC LIMIT ?
            """,
            (limit,),
        ).fetchall()
        return [dict(row) for row in rows]

init_copilot_db()
