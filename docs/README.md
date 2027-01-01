# Documentation

<table>
  <tr>
    <td width="33%" valign="top"><img src="images/objects/wallet.webp" width="84" alt=""><br><b><a href="architecture/README.md">Architecture</a></b><br>Services, guarantees and design decisions.</td>
    <td width="33%" valign="top"><img src="images/objects/card.webp" width="84" alt=""><br><b><a href="architecture/life-of-a-payment.md">Life of a payment</a></b><br>How a payment is processed, and how failures are handled.</td>
    <td width="33%" valign="top"><img src="images/objects/receipt.webp" width="84" alt=""><br><b><a href="architecture/the-books.md">Ledger</a></b><br>The double-entry ledger, explained with one sale.</td>
  </tr>
  <tr>
    <td valign="top"><img src="images/objects/key.webp" width="84" alt=""><br><b><a href="architecture/security.md">Security</a></b><br>Authentication, permissions, data protection and known limits.</td>
    <td valign="top"><img src="images/objects/calendar.webp" width="84" alt=""><br><b><a href="scorecard.md">Scorecard</a></b><br>Measured performance, accuracy and availability, including missed targets.</td>
    <td valign="top"><img src="images/objects/envelope.webp" width="84" alt=""><br><b><a href="runbooks/README.md">Runbooks</a></b><br>What each alert means and how to respond.</td>
  </tr>
  <tr>
    <td width="33%" valign="top"><img src="images/objects/bag.webp" width="84" alt=""><br><b><a href="architecture/performance.md">Performance</a></b><br>Busy shops, traffic peaks and large datasets.</td>
    <td width="33%" valign="top"><img src="images/objects/shield.webp" width="84" alt=""><br><b><a href="architecture/reliability.md">Reliability</a></b><br>Idempotency, recovery, failover and releases.</td>
    <td width="33%" valign="top"><img src="images/objects/bank.webp" width="84" alt=""><br><b><a href="architecture/hosting.md">Hosting</a></b><br>Oracle Cloud, AWS, Kubernetes and local setups compared.</td>
  </tr>
</table>

## Quick links

| Topic | Page |
| --- | --- |
| All features | [Features](features.md) |
| What is on the live demo | [Feature availability](architecture/hosting.md#feature-availability) |
| Running it locally | [Getting started](../README.md#getting-started) |
| Integrating payments | `/docs` on the website, the [client libraries](../sdks/README.md), the [sample shop](../examples/shop/README.md) |
| Design decisions | [Decisions](architecture/README.md#decisions) |
| Sources and credits | [Credits](credits.md) |
| Permissions | [Overview by role](permissions.md), generated from [the policies](../ruby/gems/jwallet-policy/README.md) |
| Database changes | [Migrations and queries](../db/README.md) |
| User interface | [Design guidelines](../web/DESIGN.md) and the [website](../web/README.md) |
| Deployment | [Free on Oracle](../deploy/oracle/README.md), [AWS](../deploy/aws/README.md), [Kubernetes](../deploy/k8s/README.md) |
| Monitoring | [Observability](../observability/README.md) |
| Testing | [Cross-service tests](../test/README.md) |
| Proofs and fault injection tests | [Correctness](correctness.md) |
| Diagrams | [How to edit them](drawings/README.md) |
