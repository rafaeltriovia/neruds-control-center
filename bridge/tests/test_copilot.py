import copilot_store
import pytest


def _headers(token):
    return {"Authorization": f"Bearer {token}"}


def _payload(**overrides):
    data = {
        "kind": "completar_publicacao",
        "title": "Completar publicação 150 com DOI e resumo",
        "description": "Muse encontrou a fonte; preencher DOI, ano e resumo.",
        "payload": {"nid": 150, "doi": "10.0000/exemplo"},
        "risk": "baixo",
    }
    data.update(overrides)
    return data


def test_store_create_list_decide_result_audit(temp_db):
    proposal = copilot_store.create_proposal(
        kind="criar_rascunho_noticia",
        title="Rascunho de notícia do edital",
        description="Texto proposto pelo Muse a partir do edital.",
        payload={"title": "Edital aberto"},
        risk="medio",
        proposed_by="coordenador.test",
    )
    assert proposal["status"] == "pendente"
    assert proposal["payload"] == {"title": "Edital aberto"}
    assert proposal["payload_hash"]
    assert [e["event_type"] for e in proposal["events"]] == ["proposta_criada"]

    assert len(copilot_store.list_proposals(status="pendente")) == 1
    assert copilot_store.list_proposals(status="executada") == []

    decided = copilot_store.decide(
        proposal["id"],
        actor="revisor.test",
        decision="aprovada_para_execucao",
        note="Fonte conferida.",
    )
    assert decided["status"] == "aprovada_para_execucao"
    assert decided["decided_by"] == "revisor.test"

    # Decisão é única: não dá para decidir de novo.
    with pytest.raises(ValueError, match="já decidida"):
        copilot_store.decide(
            proposal["id"],
            actor="revisor.test",
            decision="recusada",
            note="tarde demais",
        )

    done = copilot_store.record_result(
        proposal["id"],
        actor="coordenador.test",
        result="executada",
        note="Rascunho criado no portal (nid 999), sem publicar.",
    )
    assert done["status"] == "executada"
    assert done["executed_at"]

    trail = copilot_store.audit_trail()
    assert [item["event_type"] for item in trail] == [
        "executada",
        "aprovada",
        "proposta_criada",
    ]
    assert all(item["proposal_id"] == proposal["id"] for item in trail)


def test_store_rejects_unknown_kind_risk_and_status(temp_db):
    with pytest.raises(ValueError, match="tipo de proposta desconhecido"):
        copilot_store.create_proposal(
            kind="apagar_tudo",
            title="Não pode",
            description="Tipo fora da lista.",
            payload={},
            risk="baixo",
            proposed_by="coordenador.test",
        )
    with pytest.raises(ValueError, match="risco inválido"):
        copilot_store.create_proposal(
            kind="outra",
            title="Risco errado",
            description="Risco fora da lista.",
            payload={},
            risk="altissimo",
            proposed_by="coordenador.test",
        )
    with pytest.raises(ValueError, match="status inválido"):
        copilot_store.list_proposals(status="qualquer")


def test_store_refusal_requires_note_and_blocks_result(temp_db):
    proposal = copilot_store.create_proposal(
        kind="outra",
        title="Proposta duvidosa",
        description="Sem fonte.",
        payload={},
        risk="alto",
        proposed_by="coordenador.test",
    )
    with pytest.raises(ValueError, match="motivo da recusa"):
        copilot_store.decide(
            proposal["id"], actor="revisor.test", decision="recusada", note=""
        )
    refused = copilot_store.decide(
        proposal["id"],
        actor="revisor.test",
        decision="recusada",
        note="Sem fonte confirmada.",
    )
    assert refused["status"] == "recusada"
    with pytest.raises(ValueError, match="só propostas aprovadas"):
        copilot_store.record_result(
            proposal["id"], actor="coordenador.test", result="executada", note=None
        )


async def test_endpoints_create_list_approve_audit(
    async_client, publicador_session, revisor_session
):
    token, _ = publicador_session
    created = await async_client.post(
        "/copilot/proposals", json=_payload(), headers=_headers(token)
    )
    assert created.status_code == 201
    proposal = created.json()["proposal"]
    assert proposal["status"] == "pendente"
    assert proposal["proposed_by"] == "coordenador.test"

    listed = await async_client.get(
        "/copilot/proposals?status=pendente", headers=_headers(token)
    )
    assert listed.status_code == 200
    assert [item["id"] for item in listed.json()["items"]] == [proposal["id"]]

    revisor_token, _ = revisor_session
    decided = await async_client.post(
        f"/copilot/proposals/{proposal['id']}/decision",
        json={"decision": "aprovada_para_execucao", "note": "Ok, fonte conferida."},
        headers=_headers(revisor_token),
    )
    assert decided.status_code == 200
    assert decided.json()["proposal"]["status"] == "aprovada_para_execucao"

    result = await async_client.post(
        f"/copilot/proposals/{proposal['id']}/result",
        json={"result": "executada", "note": "Campos preenchidos; segue rascunho."},
        headers=_headers(token),
    )
    assert result.status_code == 200
    assert result.json()["proposal"]["status"] == "executada"

    audit = await async_client.get("/copilot/audit", headers=_headers(token))
    assert audit.status_code == 200
    assert [item["event_type"] for item in audit.json()["items"]] == [
        "executada",
        "aprovada",
        "proposta_criada",
    ]


async def test_endpoints_refuse_flow(async_client, publicador_session, revisor_session):
    token, _ = publicador_session
    created = await async_client.post(
        "/copilot/proposals", json=_payload(), headers=_headers(token)
    )
    proposal_id = created.json()["proposal"]["id"]
    revisor_token, _ = revisor_session

    sem_motivo = await async_client.post(
        f"/copilot/proposals/{proposal_id}/decision",
        json={"decision": "recusada"},
        headers=_headers(revisor_token),
    )
    assert sem_motivo.status_code == 422

    refused = await async_client.post(
        f"/copilot/proposals/{proposal_id}/decision",
        json={"decision": "recusada", "note": "Fonte não confere."},
        headers=_headers(revisor_token),
    )
    assert refused.status_code == 200
    assert refused.json()["proposal"]["status"] == "recusada"


async def test_extensionista_has_no_copilot_access(
    async_client, extensionista_session, publicador_session
):
    token, _ = extensionista_session
    created = await async_client.post(
        "/copilot/proposals", json=_payload(), headers=_headers(token)
    )
    assert created.status_code == 403

    listed = await async_client.get("/copilot/proposals", headers=_headers(token))
    assert listed.status_code == 403

    audit = await async_client.get("/copilot/audit", headers=_headers(token))
    assert audit.status_code == 403

    # Mesmo existindo uma proposta, extensionista não decide.
    pub_token, _ = publicador_session
    proposal_id = (
        await async_client.post(
            "/copilot/proposals", json=_payload(), headers=_headers(pub_token)
        )
    ).json()["proposal"]["id"]
    decided = await async_client.post(
        f"/copilot/proposals/{proposal_id}/decision",
        json={"decision": "aprovada_para_execucao"},
        headers=_headers(token),
    )
    assert decided.status_code == 403


async def test_copilot_requires_session(async_client):
    assert (await async_client.get("/copilot/proposals")).status_code == 401
    assert (
        await async_client.post("/copilot/proposals", json=_payload())
    ).status_code == 401
