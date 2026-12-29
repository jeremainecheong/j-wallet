// jwallet in the checkout made of blocks. No build step: this is the file as written.
(() => {
  const { registerPaymentMethod } = window.wc.wcBlocksRegistry;
  const { createElement } = window.wp.element;
  const { decodeEntities } = window.wp.htmlEntities;
  const settings = window.wc.wcSettings.getSetting("jwallet_data", {});
  const title = decodeEntities(settings.title || "jwallet");
  const Label = () =>
    createElement(
      "span",
      { style: { display: "flex", width: "100%", alignItems: "center", justifyContent: "space-between", gap: "0.5rem" } },
      title,
      createElement("img", { src: settings.icon, alt: "", width: 24, height: 24 }),
    );
  const Content = () => createElement("p", null, decodeEntities(settings.description || ""));
  registerPaymentMethod({
    name: "jwallet",
    label: createElement(Label),
    ariaLabel: title,
    content: createElement(Content),
    edit: createElement(Content),
    canMakePayment: () => true,
    placeOrderButtonLabel: settings.button,
    supports: { features: settings.supports },
  });
})();
