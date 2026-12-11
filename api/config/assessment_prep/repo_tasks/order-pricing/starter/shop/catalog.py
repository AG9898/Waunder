"""Product catalog storage.

Production reads the catalog from the merchandising service; checkout only needs lookups by
SKU, so the pricing service depends on this small in-memory repository interface.
"""

from __future__ import annotations

from typing import Iterable, Iterator

from shop.errors import UnknownProduct
from shop.models import Product


class InMemoryCatalog:
    def __init__(self, products: Iterable[Product] = ()) -> None:
        self._products: dict[str, Product] = {}
        for product in products:
            self.add(product)

    def add(self, product: Product) -> None:
        if product.unit_price < 0:
            raise ValueError(f"{product.sku}: unit price cannot be negative")
        self._products[self._key(product.sku)] = product

    def get(self, sku: str) -> Product:
        try:
            return self._products[self._key(sku)]
        except KeyError:
            raise UnknownProduct(f"unknown SKU {sku!r}") from None

    def __contains__(self, sku: object) -> bool:
        return isinstance(sku, str) and self._key(sku) in self._products

    def __iter__(self) -> Iterator[Product]:
        return iter(self._products.values())

    @staticmethod
    def _key(sku: str) -> str:
        return sku.strip().upper()
