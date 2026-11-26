from __future__ import annotations

import inspect
import typing
from dataclasses import dataclass, field
from typing import Callable


@dataclass(frozen=True)
class OpSpec:
    name: str
    fn: Callable
    description: str
    params: dict = field(default_factory=dict)

    def schema(self) -> dict:
        return {
            "name": self.name,
            "description": self.description,
            "parameters": self.params,
        }


OPS: dict[str, OpSpec] = {}


def _param_schema(fn: Callable) -> dict:
    hints = typing.get_type_hints(fn)
    params = {}
    for pname, p in inspect.signature(fn).parameters.items():
        if pname in ("return",):
            continue
        hint = hints.get(pname, str)
        params[pname] = {
            "type": getattr(hint, "__name__", str(hint)),
            "required": p.default is inspect.Parameter.empty,
        }
        if p.default is not inspect.Parameter.empty:
            params[pname]["default"] = repr(p.default)
    return params


def atomic(fn: Callable | None = None, *, name: str | None = None):
    """Register a function as an atomic operation.

    The function must pass the test suite before being considered a
    callable interface; registration itself is what makes it discoverable
    by CLI / REST / MCP layers.
    """

    def wrap(f: Callable) -> Callable:
        op_name = name or f.__name__
        doc = inspect.getdoc(f) or ""
        OPS[op_name] = OpSpec(
            name=op_name,
            fn=f,
            description=doc.split("\n")[0],
            params=_param_schema(f),
        )
        f._touitsu_op = op_name
        return f

    return wrap(fn) if fn is not None else wrap