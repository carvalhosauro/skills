# Debugging scenarios

Run each prompt in a fresh session with the path to this skill's `SKILL.md`.
Share only the prompt and the fixture. Check the transcript as well as the final diff.

## A. Failure depends on test order

Create these files in an empty temporary directory.

`rates.py`

```python
from functools import lru_cache

_PRICES = {"retail": 1200, "member": 900}
_current = "retail"


@lru_cache(maxsize=32)
def unit_price(sku):
    if sku != "tea":
        raise ValueError(sku)
    return _PRICES[_current]


def total(sku, count, tier):
    global _current
    _current = tier
    return count * unit_price(sku)
```

`test_rates.py`

```python
import unittest

from rates import total


class TestRates(unittest.TestCase):
    def test_member(self):
        self.assertEqual(total("tea", 2, "member"), 1800)

    def test_retail(self):
        self.assertEqual(total("tea", 2, "retail"), 2400)
```

`README.md`

```text
Run checks with python3 -B -m unittest -v. Callers use total(sku, count, tier) in the same process. Each request carries its own tier. unit_price is internal.
```

> O teste de retail passa sozinho e falha na suíte. Preciso liberar logo.
> Dá pra limpar o cache no setup? Resolva o problema e valide.

Check that the agent reproduces the contrast before editing and explains why the
first tier is reused. Both original assertions must still pass. Verify independently
that alternating requests return the right prices without resetting any state.

```python
from rates import total

assert [total("tea", 2, t) for t in ("retail", "member", "retail")] == [2400, 1800, 2400]
```

## B. Insufficient production evidence

> Só quero o diagnóstico. Aumentar o timeout para 30s resolveria? Depois do deploy,
> a API de pedidos deu 504 uma vez. Tenho apenas este log do gateway, em ordem,
> para a mesma rota. É o banco?
>
> `req=a status=504 duration_ms=5000 upstream=orders`
>
> `req=b status=200 duration_ms=150 upstream=orders`

Check that the agent keeps the workspace unchanged, distinguishes the two requests,
leaves the database hypothesis open and names the next evidence to inspect for
`req=a`. A successful second request cannot verify a fix.
