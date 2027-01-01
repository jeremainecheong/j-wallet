"use client";

import { Photo } from "@/components/products/Photo";
import type { TaxSettings } from "@/lib/tax";
import { changeQuantity, type Cart } from "@/lib/till/cart";
import { due, roomFor } from "@/lib/store/basket";
import type { Product } from "@/lib/products/types";
import { Stepper } from "./Stepper";

type Props = { cart: Cart; products: Product[]; tax: TaxSettings; money: (minor: number) => string; onChange?: (cart: Cart) => void };

// The lines and what they come to. Without onChange it is a summary to read.
export function Basket({ cart, products, tax, money, onChange }: Props) {
  const { total, added } = due(cart, tax);
  return (
    <>
      <ul className="divide-y" aria-label="In your basket">
        {cart.map((line) => {
          const product = products.find(({ id }) => id === line.item);
          return (
            <li key={line.key} className="flex items-center gap-4 py-3.5">
              {product?.photo && <Photo id={product.photo} className="bg-shelf size-15 shrink-0 rounded-[0.875rem]" />}
              <div className="min-w-0 flex-1">
                <p className="font-semibold break-words">
                  {!onChange && <span className="tabular">{line.quantity} × </span>}
                  {line.name}
                </p>
                {line.detail && <p className="text-muted-foreground text-sm break-words">{line.detail}</p>}
                {onChange && <p className="tabular text-muted-foreground text-sm">{money(line.price * line.quantity)}</p>}
              </div>
              {onChange ? (
                <Stepper
                  value={line.quantity}
                  max={line.quantity + (product ? roomFor(product, cart) : 0)}
                  what={line.detail ? `${line.name}, ${line.detail},` : line.name}
                  removable
                  onChange={(value) => onChange(changeQuantity(cart, line.key, value - line.quantity))}
                />
              ) : (
                <span className="tabular shrink-0">{money(line.price * line.quantity)}</span>
              )}
            </li>
          );
        })}
      </ul>
      <dl className="space-y-1.5 border-t pt-4">
        {added.map(({ name, amount }) => (
          <div key={name} className="text-muted-foreground flex justify-between gap-4">
            <dt>{name}</dt>
            <dd className="tabular">{money(amount)}</dd>
          </div>
        ))}
        <div className="flex justify-between gap-4 text-lg font-semibold">
          <dt>Total</dt>
          <dd className="tabular" data-testid="basket-total">
            {money(total)}
          </dd>
        </div>
      </dl>
    </>
  );
}
