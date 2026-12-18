import sqlite3

import copilot_store
import mission_store


def _headers(token):
    return {"Authorization": f"Bearer {token}"}


def _proposal_payload(**overrides):
    data = {
        "kind": "completar_publicacao",
        "title": "Completar publicação 150 com DOI e resumo",
        "description": "Muse encontrou a fonte; preencher DOI, ano e resumo.",
        "payload": {"nid": 150},
        "risk": "baixo",
    }
    data.update(overrides)
    return data


async def _create_token(async_client, session_token, **overrides):
    body = {"name": "muse-producao"}
    body.update(overrides)
    response = await async_client.post(
        "/copilot/service-tokens", json=body, headers=_headers(session_token)
    )
    assert response.status_code == 201, response.text
    return response.json()["token"]


async def test_create_list_revoke_and_secret_not_persisted(
    async_client, publicador_session
):
    session_token, _ = publicador_session
    token = await _create_token(async_client, session_token)
    secret = token["secret"]
    assert secret.startswith("ncc_svc_")
    assert token["scopes"] == ["proposals:create", "proposals:result"]
    assert token["created_by"] == "coordenador.test"
    assert token["expires_at"] > token["created_at"]
    assert token["revoked"] is False

    # Segredo nunca persistido: só o hash no banco.
    conn = sqlite3.connect(mission_store.DB_PATH)
    rows = conn.execute(
        "SELECT token_key, token_hash FROM copilot_service_token"
    ).fetchall()
    assert rows and all(secret not in str(row) for row in rows)
    assert len(rows[0][1]) == 64  # sha256 hex

    listed = await async_client.get(
        "/copilot/service-tokens", headers=_headers(session_token)
    )
    assert listed.status_code == 200
    item = listed.json()["items"][0]
    assert "secret" not in item and "token_hash" not in item

    revoked = await async_client.delete(
        f"/copilot/service-tokens/{token['id']}", headers=_headers(session_token)
    )
    assert revoked.status_code == 200
    assert revoked.json()["token"]["revoked"] is True

    # Revogado não autentica mais.
    denied = await async_client.post(
        "/copilot/proposals", json=_proposal_payload(), headers=_headers(secret)
    )
    assert denied.status_code == 401

    events = [e["event_type"] for e in copilot_store.service_token_audit()]
    assert "token_criado" in events and "token_revogado" in events


async def test_extensionista_and_revisor_cannot_manage_tokens(
    async_client, extensionista_session, revisor_session
):
    for session_token, _ in (extensionista_session, revisor_session):
        created = await async_client.post(
            "/copilot/service-tokens",
            json={"name": "tentativa"},
            headers=_headers(session_token),
        )
        assert created.status_code == 403
        listed = await async_client.get(
            "/copilot/service-tokens", headers=_headers(session_token)
        )
        assert listed.status_code == 403


async def test_service_flow_propose_approve_result(
    async_client, publicador_session, revisor_session
):
    session_token, _ = publicador_session
    revisor_token, _ = revisor_session
    token = await _create_token(async_client, session_token)
    secret = token["secret"]

    created = await async_client.post(
        "/copilot/proposals", json=_proposal_payload(), headers=_headers(secret)
    )
    assert created.status_code == 201, created.text
    proposal = created.json()["proposal"]
    assert proposal["status"] == "pendente"
    assert proposal["proposed_by"] == "muse (serviço: muse-producao)"

    # Serviço não aprova, não lista, não gerencia tokens, não acessa o resto.
    for method, path, body in (
        ("post", f"/copilot/proposals/{proposal['id']}/decision",
         {"decision": "aprovada_para_execucao"}),
        ("get", "/copilot/proposals", None),
        ("get", "/copilot/service-tokens", None),
        ("get", "/copilot/audit", None),
        ("get", "/auth/me", None),
    ):
        response = await getattr(async_client, method)(
            path, json=body, headers=_headers(secret)
        ) if body else await getattr(async_client, method)(
            path, headers=_headers(secret)
        )
        assert response.status_code == 403, (path, response.text)

    # Resultado antes da aprovação é recusado.
    early = await async_client.post(
        f"/copilot/proposals/{proposal['id']}/result",
        json={"result": "executada"},
        headers=_headers(secret),
    )
    assert early.status_code == 422

    approved = await async_client.post(
        f"/copilot/proposals/{proposal['id']}/decision",
        json={"decision": "aprovada_para_execucao", "note": "Fonte conferida."},
        headers=_headers(revisor_token),
    )
    assert approved.status_code == 200

    done = await async_client.post(
        f"/copilot/proposals/{proposal['id']}/result",
        json={"result": "executada", "note": "Campos preenchidos, sem publicar."},
        headers=_headers(secret),
    )
    assert done.status_code == 200, done.text
    assert done.json()["proposal"]["status"] == "executada"
    events = done.json()["proposal"]["events"]
    assert events[-1]["actor"] == "muse (serviço: muse-producao)"


async def test_scope_denied_and_invalid_expired(
    async_client, publicador_session
):
    session_token, _ = publicador_session
    only_create = await _create_token(
        async_client, session_token, name="so-propoe", scopes=["proposals:create"]
    )
    denied = await async_client.post(
        "/copilot/proposals/1/result",
        json={"result": "executada"},
        headers=_headers(only_create["secret"]),
    )
    assert denied.status_code == 403

    invalid = await async_client.post(
        "/copilot/proposals",
        json=_proposal_payload(),
        headers=_headers("ncc_svc_000000000000_segredo-errado"),
    )
    assert invalid.status_code == 401

    # Expirado: força a data no banco.
    conn = sqlite3.connect(mission_store.DB_PATH)
    conn.execute(
        "UPDATE copilot_service_token SET expires_at='2020-01-01T00:00:00+00:00'"
        " WHERE id=?",
        (only_create["id"],),
    )
    conn.commit()
    expired = await async_client.post(
        "/copilot/proposals",
        json=_proposal_payload(),
        headers=_headers(only_create["secret"]),
    )
    assert expired.status_code == 401

    # Escopo fora da lista fechada e validade acima do teto são recusados.
    bad_scope = await async_client.post(
        "/copilot/service-tokens",
        json={"name": "escopo-ruim", "scopes": ["proposals:approve"]},
        headers=_headers(session_token),
    )
    assert bad_scope.status_code == 422
    bad_days = await async_client.post(
        "/copilot/service-tokens",
        json={"name": "longo-demais", "expires_days": 400},
        headers=_headers(session_token),
    )
    assert bad_days.status_code == 422


async def test_rate_limit(async_client, publicador_session, monkeypatch):
    session_token, _ = publicador_session
    token = await _create_token(async_client, session_token, name="limitado")
    monkeypatch.setattr(copilot_store, "SERVICE_RATE_LIMIT_PER_MINUTE", 2)
    copilot_store._rate_hits.clear()
    for _ in range(2):
        ok = await async_client.post(
            "/copilot/proposals",
            json=_proposal_payload(),
            headers=_headers(token["secret"]),
        )
        assert ok.status_code == 201
    limited = await async_client.post(
        "/copilot/proposals",
        json=_proposal_payload(),
        headers=_headers(token["secret"]),
    )
    assert limited.status_code == 429
    copilot_store._rate_hits.clear()
