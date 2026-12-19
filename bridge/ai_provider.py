"""Provedor de IA opcional (NVIDIA NIM) para o bridge.

Regras do NERUDS: a IA apenas propõe; humano aprova ou recusa; rascunho é o
padrão; toda sugestão deve ser registrada na trilha de auditoria pelo chamador.
Este módulo nunca publica, aprova ou altera conteúdo do portal.

Desativado por padrão. Para ativar, defina no ambiente do bridge:
    NERUDS_AI_PROVIDER=nvidia-nim
    NVIDIA_API_KEY=<chave gerada em build.nvidia.com>   # nunca commitar
    NVIDIA_NIM_MODEL=<modelo>                            # opcional
    NVIDIA_NIM_EMBED_MODEL=<modelo de embeddings>        # opcional

Sem essas variáveis, `get_provider()` retorna None e o bridge segue sem IA
(fallback), sem quebrar nenhum fluxo existente.
"""

from __future__ import annotations

import os
from dataclasses import dataclass
from typing import Protocol

import httpx

NIM_BASE_URL = "https://integrate.api.nvidia.com/v1"
DEFAULT_CHAT_MODEL = "meta/llama-3.1-8b-instruct"
DEFAULT_EMBED_MODEL = "nvidia/nv-embedqa-e5-v5"


class AIProviderError(RuntimeError):
    pass


class AIProvider(Protocol):
    name: str

    def suggest_metadata(self, title: str, abstract: str) -> dict: ...
    def summarize(self, text: str, max_chars: int = 600) -> str: ...
    def embed(self, texts: list[str]) -> list[list[float]]: ...


@dataclass
class NvidiaNimProvider:
    api_key: str
    chat_model: str = DEFAULT_CHAT_MODEL
    embed_model: str = DEFAULT_EMBED_MODEL
    base_url: str = NIM_BASE_URL
    timeout: float = 30.0
    name: str = "nvidia-nim"

    def _post(self, path: str, payload: dict) -> dict:
        try:
            resp = httpx.post(
                f"{self.base_url}{path}",
                json=payload,
                headers={"Authorization": f"Bearer {self.api_key}"},
                timeout=self.timeout,
            )
            resp.raise_for_status()
            return resp.json()
        except httpx.HTTPError as exc:  # rede, 429 do tier gratuito, etc.
            raise AIProviderError(f"NVIDIA NIM indisponível: {exc}") from exc

    def _chat(self, system: str, user: str) -> str:
        data = self._post(
            "/chat/completions",
            {
                "model": self.chat_model,
                "messages": [
                    {"role": "system", "content": system},
                    {"role": "user", "content": user},
                ],
                "temperature": 0.2,
            },
        )
        return data["choices"][0]["message"]["content"].strip()

    def suggest_metadata(self, title: str, abstract: str) -> dict:
        """Sugestão (proposta) de metadados; humano revisa antes de qualquer uso."""
        text = self._chat(
            "Você ajuda operadores do portal NERUDS. Responda em JSON com as "
            "chaves: area, linha_pesquisa, palavras_chave (lista), tipo_publicacao. "
            "Não invente dados que não estejam no título/resumo.",
            f"Título: {title}\nResumo: {abstract}",
        )
        return {"provider": self.name, "model": self.chat_model, "suggestion": text}

    def summarize(self, text: str, max_chars: int = 600) -> str:
        return self._chat(
            f"Resuma em português, em até {max_chars} caracteres, sem inventar fatos.",
            text,
        )[:max_chars]

    def embed(self, texts: list[str]) -> list[list[float]]:
        data = self._post(
            "/embeddings",
            {"model": self.embed_model, "input": texts, "input_type": "query"},
        )
        return [item["embedding"] for item in data["data"]]


def get_provider(env: dict | None = None) -> AIProvider | None:
    """Retorna o provedor configurado ou None (fallback sem IA)."""
    env = os.environ if env is None else env
    if env.get("NERUDS_AI_PROVIDER", "").strip().lower() != "nvidia-nim":
        return None
    api_key = env.get("NVIDIA_API_KEY", "").strip()
    if not api_key:
        return None
    return NvidiaNimProvider(
        api_key=api_key,
        chat_model=env.get("NVIDIA_NIM_MODEL", DEFAULT_CHAT_MODEL),
        embed_model=env.get("NVIDIA_NIM_EMBED_MODEL", DEFAULT_EMBED_MODEL),
    )
