# Documentation

<table>
  <tr>
    <td width="33%" valign="top"><img src="images/objects/wallet.webp" width="84" alt=""><br><b><a href="architecture/README.md">Architecture</a></b><br>What each service does, what it guarantees, and where that is enforced.</td>
    <td width="33%" valign="top"><img src="images/objects/card.webp" width="84" alt=""><br><b><a href="architecture/life-of-a-payment.md">Life of a payment</a></b><br>From pressing Pay to the ledger entry, and what happens when Stripe does not answer.</td>
    <td width="33%" valign="top"><img src="images/objects/receipt.webp" width="84" alt=""><br><b><a href="architecture/the-books.md">How the books work</a></b><br>The double-entry ledger, explained by following one sale line by line.</td>
  </tr>
  <tr>
    <td valign="top"><img src="images/objects/key.webp" width="84" alt=""><br><b><a href="architecture/security.md">Security</a></b><br>Who is allowed to do what, where that is decided, and the known limits.</td>
    <td valign="top"><img src="images/objects/calendar.webp" width="84" alt=""><br><b><a href="scorecard.md">Scorecard</a></b><br>Measured speed, accuracy and uptime, including the targets we missed.</td>
    <td valign="top"><img src="images/objects/envelope.webp" width="84" alt=""><br><b><a href="runbooks/README.md">Runbooks</a></b><br>What each alert means, what to do about it, and what never to do.</td>
  </tr>
  <tr>
    <td width="33%" valign="top"><img src="images/objects/bag.webp" width="84" alt=""><br><b><a href="architecture/performance.md">Speed and scale</a></b><br>How it stays fast for busy shops, in a rush, and with years of data.</td>
    <td width="33%" valign="top"><img src="images/objects/shield.webp" width="84" alt=""><br><b><a href="architecture/reliability.md">When things break</a></b><br>What happens with repeated requests, crashes and lost servers, and during a release.</td>
    <td width="33%" valign="top"><img src="images/objects/bank.webp" width="84" alt=""><br><b><a href="architecture/hosting.md">Where it runs</a></b><br>Oracle, AWS, Kubernetes and your own computer, compared with diagrams.</td>
  </tr>
</table>

## Quick links

| | |
| --- | --- |
| See everything it does | [Features](features.md) |
| Know what is on the live demo and what is not | [Feature availability](architecture/hosting.md#feature-availability) |
| Run it on your machine | [Getting started](../README.md#getting-started) |
| Take payments from your own code | `/docs` on the website, the [client libraries](../sdks/README.md), the [sample shop](../examples/shop/README.md) |
| Know why something was built this way | [Decisions](architecture/README.md#decisions) |
| See where the ideas came from | [Credits](credits.md) |
| Know or change who may do what | [Permissions](permissions.md), written from [the rules](../ruby/gems/jwallet-policy/README.md) |
| Change the database | [Migrations and queries](../db/README.md) |
| Change a screen | [Design notes](../web/DESIGN.md) and the [website](../web/README.md) |
| Put it online | [Free on Oracle](../deploy/oracle/README.md), [AWS](../deploy/aws/README.md), [Kubernetes](../deploy/k8s/README.md) |
| Watch it run | [Observability](../observability/README.md) |
| Try to break it | [Tests across services](../test/README.md) |
| Know what is proven about the money, and what is not | [Correctness](correctness.md) |
| Change a drawing | [Drawings](drawings/README.md) |
