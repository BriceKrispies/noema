// Custom elements are registered by a standard class decorator and defined from the
// data-element attribute of each element in the page.
export type ElementCtor = CustomElementConstructor;

const registry = new Map<string, ElementCtor>();

export function registerElement(tag: string, ctor: ElementCtor): void {
  registry.set(tag, ctor);
}

export function element(tag: string) {
  return function <C extends ElementCtor>(value: C, _context: ClassDecoratorContext<C>): C {
    registerElement(tag, value);
    return value;
  };
}

export function upgradeFromAttributes(root: ParentNode = document): string[] {
  const defined: string[] = [];
  for (const node of root.querySelectorAll<HTMLElement>("[data-element]")) {
    const name = node.dataset.element ?? "";
    const ctor = registry.get(name);
    if (!ctor) {
      console.warn(`no element registered for ${name}`);
      continue;
    }
    if (!customElements.get(name)) {
      customElements.define(name, ctor);
    }
    defined.push(name);
  }
  return defined;
}
