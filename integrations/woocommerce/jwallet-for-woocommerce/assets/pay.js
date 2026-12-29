// Opens the jwallet checkout over the shop's own payment page, and goes on to the thank-you page once it is paid.
(() => {
  const button = document.querySelector("[data-jwallet-order]");
  // Without our script the button is an ordinary link to the same checkout.
  if (!button || !window.JWallet) return;
  const done = () => window.location.assign(button.dataset.jwalletBack);
  const open = () =>
    window.JWallet.open({
      order: button.dataset.jwalletOrder,
      // A moment to read "Paid".
      onPaid: () => setTimeout(done, 1500),
      onClose: (payment) => payment && done(),
    });
  button.addEventListener("click", (event) => {
    if (event.metaKey || event.ctrlKey || event.shiftKey) return;
    event.preventDefault();
    open();
  });
  open();
})();
