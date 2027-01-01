# Documentation

<table>
  <tr>
    <td width="33%" valign="top"><img src="images/objects/wallet.webp" width="84" alt=""><br><b><a href="architecture/README.md">Architecture</a></b><br>The services, what each guarantees, and where that is enforced.</td>
    <td width="33%" valign="top"><img src="images/objects/card.webp" width="84" alt=""><br><b><a href="architecture/life-of-a-payment.md">Life of a payment</a></b><br>From the button to the books, and what happens when Stripe does not answer.</td>
    <td width="33%" valign="top"><img src="images/objects/receipt.webp" width="84" alt=""><br><b><a href="architecture/the-books.md">How the books work</a></b><br>The double-entry ledger, one sale followed line by line, and the tables.</td>
  </tr>
  <tr>
    <td valign="top"><img src="images/objects/key.webp" width="84" alt=""><br><b><a href="architecture/security.md">Security</a></b><br>Who may do what, where that is decided, and the known limits.</td>
    <td valign="top"><img src="images/objects/calendar.webp" width="84" alt=""><br><b><a href="scorecard.md">Scorecard</a></b><br>Speed, accuracy and uptime as measured, misses included.</td>
    <td valign="top"><img src="images/objects/envelope.webp" width="84" alt=""><br><b><a href="runbooks/README.md">Runbooks</a></b><br>What every alert means, what to do, and what never to do.</td>
  </tr>
  <tr>
    <td width="33%" valign="top"><img src="images/objects/bag.webp" width="84" alt=""><br><b><a href="architecture/performance.md">Speed and scale</a></b><br>Sharded balances, overload, reports, and years of business in the books.</td>
    <td width="33%" valign="top"><img src="images/objects/shield.webp" width="84" alt=""><br><b><a href="architecture/reliability.md">When things break</a></b><br>Repeats, crashes, lost servers, and releases nobody notices.</td>
    <td width="33%" valign="top"><img src="images/objects/bank.webp" width="84" alt=""><br><b><a href="architecture/hosting.md">Where it runs</a></b><br>Oracle, AWS, Kubernetes and your computer, drawn and compared.</td>
  </tr>
</table>

## If you want to

| | |
| --- | --- |
| See everything it does | [Features](features.md) |
| Know what is on the live demo and what is not | [Which part runs where](architecture/hosting.md#which-part-runs-where) |
| Run it on your machine | [Run it](../README.md#run-it) |
| Take payments from your own code | `/docs` on the website, the [client libraries](../sdks/README.md), the [sample shop](../examples/shop/README.md) |
| Know why something was built this way | [Decisions](architecture/README.md#decisions) |
| Know or change who may do what | [Permissions](permissions.md), written from [the rules](../ruby/gems/jwallet-policy/README.md) |
| Change the database | [Migrations and queries](../db/README.md) |
| Change a screen | [Design notes](../web/DESIGN.md) and the [website](../web/README.md) |
| Put it online | [Free on Oracle](../deploy/oracle/README.md), [AWS](../deploy/aws/README.md), [Kubernetes](../deploy/k8s/README.md) |
| Watch it run | [Observability](../observability/README.md) |
| Try to break it | [Tests across services](../test/README.md) |
| Know what is proven about the money, and what is not | [Is the money ever wrong?](correctness.md) |
| Change a drawing | [Drawings](drawings/README.md) |
