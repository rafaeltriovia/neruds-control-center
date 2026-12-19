"""Testes do provedor NVIDIA NIM com mock (sem chamar a API real)."""

import httpx
import pytest
import respx

import ai_provider


def test_disabled_by_default():
    assert ai_provider.get_provider({}) is None
    assert ai_provider.get_provider({"NERUDS_AI_PROVIDER": "nvidia-nim"}) is None


def test_enabled_with_env():
    provider = ai_provider.get_provider(
        {"NERUDS_AI_PROVIDER": "nvidia-nim", "NVIDIA_API_KEY": "nvapi-test"}
    )
    assert provider is not None
    assert provider.name == "nvidia-nim"


@respx.mock
def test_suggest_metadata_uses_openai_compatible_endpoint():
    route = respx.post("https://integrate.api.nvidia.com/v1/chat/completions").mock(
        return_value=httpx.Response(
            200,
            json={"choices": [{"message": {"content": '{"area": "Geografia"}'}}]},
        )
    )
    provider = ai_provider.NvidiaNimProvider(api_key="nvapi-test")
    result = provider.suggest_metadata("Título", "Resumo")
    assert route.called
    assert result["provider"] == "nvidia-nim"
    assert "Geografia" in result["suggestion"]


@respx.mock
def test_rate_limit_becomes_provider_error():
    respx.post("https://integrate.api.nvidia.com/v1/chat/completions").mock(
        return_value=httpx.Response(429, json={"error": "rate limited"})
    )
    provider = ai_provider.NvidiaNimProvider(api_key="nvapi-test")
    with pytest.raises(ai_provider.AIProviderError):
        provider.summarize("texto")
