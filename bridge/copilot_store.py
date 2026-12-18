from __future__ import annotations

import hashlib
import json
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


init_copilot_db()
