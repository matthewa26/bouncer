# Rule Examples

A short before-and-after for each rule: code the rule reports, and the same code fixed.

The HTML report shows these as an example diff under a finding when Bouncer can't compute the exact fix for
that finding's own code. See <doc:RuleCatalog> for what each rule checks and why it matters.

Each example is a `###` heading naming the rule ID, then a fenced `before` block and a fenced `after` block,
each tagged with the language the example is written in (for example ` ```swift before `).

The examples follow the catalog's order. Each is as small as the rule allows: a size or count rule's example
elides the bulk of the code with a `// …` comment, and a project rule's example sketches several files, each
opening with a `// File:` comment. A `// File:` line on a single-file example names the path the rule needs,
such as a test file. Opt-in rules and rules with parameters report these examples once they're enabled with
their defaults.

## Code smells

### `file-length`

```typescript before
// File: src/orders.ts (620 logical lines)
export class OrderService { /* … */ }
export class InvoiceFormatter { /* … */ }
export function parseOrderCsv(text: string): Order[] { /* … */ }
```

```typescript after
// File: src/orders/order-service.ts
export class OrderService { /* … */ }
// File: src/orders/invoice-formatter.ts
export class InvoiceFormatter { /* … */ }
// File: src/orders/parse-order-csv.ts
export function parseOrderCsv(text: string): Order[] { /* … */ }
```

### `long-function`

```typescript before
export function checkout(cart: Cart): Receipt {
  const items = cart.items.filter((item) => item.quantity > 0);
  // … 45 more lines: price, tax, discount, payment, receipt
  return receipt;
}
```

```typescript after
export function checkout(cart: Cart): Receipt {
  const items = billableItems(cart);
  const total = priceWithTax(items, cart.region);
  const payment = charge(cart.customer, total);
  return makeReceipt(items, payment);
}
```

### `deep-nesting`

```typescript before
function render(tree: Node): string {
  // … 15 levels of nested blocks
                                                                  return leaf.label;
}
```

```typescript after
function render(tree: Node): string {
  return leaves(tree).map((leaf) => leaf.label).join("\n");
}
```

### `long-lines`

```typescript before
const message = `Order ${order.id} for ${customer.name} couldn't be shipped because the address ${address.line1} is incomplete`;
```

```typescript after
const message =
  `Order ${order.id} for ${customer.name} couldn't be shipped ` +
  `because the address ${address.line1} is incomplete`;
```

### `todo-density`

```typescript before
// TODO: validate input
// FIXME: handle refunds
// HACK: skip tax for now
export function charge(order: Order): Receipt {
  return payments.charge(order.total);
}
```

```typescript after
export function charge(order: Order): Receipt {
  assertValid(order);
  return payments.charge(order.total + taxFor(order));
}
```

### `duplicate-block`

```typescript before
function saveUser(user: User): void {
  const payload = JSON.stringify(user);
  const headers = { "Content-Type": "application/json" };
  const response = http.post("/users", payload, headers);
  if (!response.ok) {
    throw new HttpError(response.status);
  }
}

function saveOrder(order: Order): void {
  const payload = JSON.stringify(order);
  const headers = { "Content-Type": "application/json" };
  const response = http.post("/users", payload, headers);
  if (!response.ok) {
    throw new HttpError(response.status);
  }
}
```

```typescript after
function postJSON(path: string, body: unknown): void {
  const headers = { "Content-Type": "application/json" };
  const response = http.post(path, JSON.stringify(body), headers);
  if (!response.ok) {
    throw new HttpError(response.status);
  }
}
```

### `commented-out-code`

```typescript before
function total(items: Item[]): number {
  // const discount = applyCoupon(items, coupon);
  // return sum(items) - discount;
  return sum(items);
}
```

```typescript after
function total(items: Item[]): number {
  return sum(items);
}
```

### `redundant-comment`

```typescript before
// increment counter
counter += 1;
```

```typescript after
counter += 1;
```

### `trailing-whitespace`

```typescript before
const total = subtotal + tax;   
```

```typescript after
const total = subtotal + tax;
```

### `secret-looking-pattern`

```typescript before
const apiKey = "example-key-not-real-0000";
```

```typescript after
const apiKey = process.env.PAYMENTS_API_KEY;
```

### `inconsistent-indent`

```python before
def load(path):
    with open(path) as handle:
        return handle.read()

def save(path, text):
  with open(path, "w") as handle:
      handle.write(text)
```

```python after
def load(path):
    with open(path) as handle:
        return handle.read()

def save(path, text):
    with open(path, "w") as handle:
        handle.write(text)
```

### `hardcoded-ip`

```typescript before
const pool = new Pool({ host: "10.0.4.17", database: "orders" });
```

```typescript after
const pool = new Pool({ host: process.env.DATABASE_HOST, database: "orders" });
```

### `duplicate-import`

```typescript before
import { readFile } from "node:fs/promises";
import { join } from "node:path";
import { writeFile } from "node:fs/promises";
```

```typescript after
import { readFile, writeFile } from "node:fs/promises";
import { join } from "node:path";
```

### `unsorted-imports`

```typescript before
import { z } from "zod";
import express from "express";
import { db } from "./db";
```

```typescript after
import express from "express";
import { z } from "zod";
import { db } from "./db";
```

### `generic-error-message`

```typescript before
if (!response.ok) {
  throw new Error("Something went wrong");
}
```

```typescript after
if (!response.ok) {
  throw new Error(`Couldn't charge order ${order.id}: payment service returned ${response.status}`);
}
```

### `resource-leak`

```python before
def read_config(path):
    handle = open(path)
    text = handle.read()
    return json.loads(text)
```

```python after
def read_config(path):
    with open(path) as handle:
        text = handle.read()
    return json.loads(text)
```

### `test-sleep`

```typescript before
// File: src/cart.test.ts
it("expires an idle cart", async () => {
  const cart = startCart();
  await new Promise((resolve) => setTimeout(resolve, 2000));
  expect(cart.expired).toBe(true);
});
```

```typescript after
// File: src/cart.test.ts
it("expires an idle cart", () => {
  jest.useFakeTimers();
  const cart = startCart();
  jest.advanceTimersByTime(2000);
  expect(cart.expired).toBe(true);
});
```

### `test-network-call`

```python before
# File: tests/test_weather.py
def test_forecast():
    response = requests.get("https://api.weather-service.io/today")
    assert response.status_code == 200
```

```python after
# File: tests/test_weather.py
@responses.activate
def test_forecast():
    responses.get("https://api.weather-service.io/today", json={"temp": 21})
    response = requests.get("https://api.weather-service.io/today")
    assert response.status_code == 200
```

### `test-real-clock`

```python before
# File: tests/test_order.py
def test_new_order_is_not_expired():
    order = Order(created=datetime.now())
    assert not order.is_expired()
```

```python after
# File: tests/test_order.py
def test_new_order_is_not_expired():
    order = Order(created=datetime(2026, 1, 1, 12, 0))
    assert not order.is_expired(now=datetime(2026, 1, 1, 12, 5))
```

### `missing-file-header`

```typescript before
export function slugify(title: string): string {
  return title.toLowerCase().replace(/\W+/g, "-");
}
```

```typescript after
// Copyright 2026 Example Corp. Licensed under the MIT License.
// SPDX-License-Identifier: MIT
export function slugify(title: string): string {
  return title.toLowerCase().replace(/\W+/g, "-");
}
```

### `abbreviation`

```typescript before
const usrMgr = new UserManager();
const btnCnt = toolbar.buttons.length;
```

```typescript after
const userManager = new UserManager();
const buttonCount = toolbar.buttons.length;
```

### `forbidden-import`

```typescript before
// File: src/ui/order-list.tsx, with "deny": ["src/ui/**=pg"]
import { Pool } from "pg";
const orders = await new Pool().query("SELECT id FROM orders");
```

```typescript after
// File: src/ui/order-list.tsx
import { fetchOrders } from "../api/orders";
const orders = await fetchOrders();
```

### `banned-function`

```c before
// With "functions": { "alloc_raw": "use pool_alloc" }
struct order *order_new(void)
{
  return alloc_raw(sizeof(struct order));
}
```

```c after
struct order *order_new(void)
{
  return pool_alloc(sizeof(struct order));
}
```

### `ticket-reference`

```typescript before
// With "patterns": ["\\bPAY-[0-9]+\\b"]
// PAY-412: round before converting, or totals drift by a cent
const total = toCents(round(order.subtotal));
```

```typescript after
// Round before converting, or totals drift by a cent
const total = toCents(round(order.subtotal));
```

### `path-traversal`

```typescript before
app.get("/files/:name", (req, res) => {
  res.sendFile(path.join(UPLOAD_DIR, req.params.name));
});
```

```typescript after
app.get("/files/:name", (req, res) => {
  res.sendFile(path.join(UPLOAD_DIR, path.basename(req.params.name)));
});
```

### `logged-secret`

```typescript before
logger.info(`Signing in ${user.email} with password ${password}`);
```

```typescript after
logger.info(`Signing in ${user.email}`);
```

### `empty-catch`

```typescript before
try {
  await syncInbox();
} catch (error) {
}
```

```typescript after
try {
  await syncInbox();
} catch (error) {
  logger.warn("Inbox sync failed; retrying on the next tick", { error });
}
```

### `null-collection-return`

```typescript before
function ordersFor(customerId: string): Order[] | null {
  const orders = db.orders.filter((order) => order.customerId === customerId);
  if (orders.length === 0) return null;
  return orders;
}
```

```typescript after
function ordersFor(customerId: string): Order[] {
  return db.orders.filter((order) => order.customerId === customerId);
}
```

### `shared-mutable-state`

```swift before
// File: Sources/App/Metrics.swift
var requestCount = 0

func recordRequest() async {
    requestCount += 1
}
```

```swift after
// File: Sources/App/Metrics.swift
actor RequestCounter {
    private(set) var count = 0

    func record() {
        count += 1
    }
}
```

### `missing-final-newline`

```typescript before
export const VERSION = "1.3.0";
```

```typescript after
export const VERSION = "1.3.0";

```

### `crlf-line-endings`

```text before
const total = subtotal + tax;\r\n
return total;\r\n
```

```text after
const total = subtotal + tax;\n
return total;\n
```

### `mixed-indentation`

```typescript before
function total(items: Item[]): number {
    let sum = 0;
	for (const item of items) sum += item.price;
    return sum;
}
```

```typescript after
function total(items: Item[]): number {
    let sum = 0;
    for (const item of items) sum += item.price;
    return sum;
}
```

### `consecutive-blank-lines`

```typescript before
import { db } from "./db";



export function load(): Order[] {
  return db.orders;
}
```

```typescript after
import { db } from "./db";

export function load(): Order[] {
  return db.orders;
}
```

### `weak-crypto`

```typescript before
const digest = createHash("md5").update(fileBuffer).digest("hex");
```

```typescript after
const digest = createHash("sha256").update(fileBuffer).digest("hex");
```

### `disabled-tls-verification`

```typescript before
const agent = new https.Agent({ rejectUnauthorized: false });
```

```typescript after
const agent = new https.Agent({ ca: readFileSync("certs/internal-ca.pem") });
```

### `insecure-http-url`

```typescript before
const API_BASE = "http://api.payments.acme.io/v1";
```

```typescript after
const API_BASE = "https://api.payments.acme.io/v1";
```

### `sql-string-building`

```typescript before
const rows = await db.query(`SELECT id, email FROM users WHERE id = ${userId}`);
```

```typescript after
const rows = await db.query("SELECT id, email FROM users WHERE id = $1", [userId]);
```

### `unpinned-dependency`

```json before
{
  "dependencies": {
    "express": "latest",
    "lodash": "*"
  }
}
```

```json after
{
  "dependencies": {
    "express": "^4.21.2",
    "lodash": "^4.17.21"
  }
}
```

### `pipe-to-shell`

```bash before
curl -fsSL https://get.example-tool.io/install.sh | sh
```

```bash after
curl -fsSLo install.sh https://get.example-tool.io/install.sh
echo "9f2c4e1ab7d3e5f60812a4b6c8d0e2f4a6b8c0d2e4f6a8b0c2d4e6f8a0b2c4d6  install.sh" | sha256sum -c -
sh install.sh
```

### `unpinned-ci-action`

```yaml before
steps:
  - uses: actions/checkout@v4
```

```yaml after
steps:
  - uses: actions/checkout@11bd71901bbe5b1630ceea73d27597364c9af683 # v4.2.2
```

## Security rules

### `ssrf`

```typescript before
app.get("/preview", async (req, res) => {
  const page = await fetch(req.query.url);
  res.send(await page.text());
});
```

```typescript after
const ALLOWED_HOSTS = new Set(["images.acme.io"]);

app.get("/preview", async (req, res) => {
  const target = new URL(String(req.query.url));
  if (!ALLOWED_HOSTS.has(target.hostname)) return res.status(400).end();
  const page = await fetch(target);
  res.send(await page.text());
});
```

### `open-redirect`

```typescript before
app.get("/login/done", (req, res) => {
  res.redirect(req.query.next);
});
```

```typescript after
app.get("/login/done", (req, res) => {
  const next = String(req.query.next ?? "/");
  res.redirect(next.startsWith("/") && !next.startsWith("//") ? next : "/");
});
```

### `cors-credentials-any-origin`

```typescript before
app.use(cors({ origin: true, credentials: true }));
```

```typescript after
app.use(cors({ origin: ["https://app.acme.io"], credentials: true }));
```

### `debug-mode-enabled`

```python before
if __name__ == "__main__":
    app.run(debug=True)
```

```python after
if __name__ == "__main__":
    app.run()
```

### `permissive-cors`

```typescript before
app.use(cors());
```

```typescript after
app.use(cors({ origin: "https://app.acme.io" }));
```

### `insecure-cookie`

```typescript before
res.cookie("session", sessionId, { httpOnly: true, secure: false });
```

```typescript after
res.cookie("session", sessionId, { httpOnly: true, secure: true, sameSite: "lax" });
```

### `xml-external-entities`

```python before
parser = etree.XMLParser(resolve_entities=True)
tree = etree.fromstring(upload, parser)
```

```python after
parser = etree.XMLParser(resolve_entities=False, no_network=True)
tree = etree.fromstring(upload, parser)
```

### `hardcoded-iv`

```typescript before
const iv = Buffer.from("0000000000000000");
const cipher = createCipheriv("aes-256-gcm", key, iv);
```

```typescript after
const iv = randomBytes(IV_LENGTH);
const cipher = createCipheriv("aes-256-gcm", key, iv);
```

### `short-crypto-key`

```typescript before
const { publicKey, privateKey } = generateKeyPairSync("rsa", { modulusLength: 1024 });
```

```typescript after
const { publicKey, privateKey } = generateKeyPairSync("rsa", { modulusLength: 3072 });
```

### `objc-shell-injection`

```objc before
system([[NSString stringWithFormat:@"convert %@ thumbnail.png", path] UTF8String]);
```

```objc after
NSTask *task = [[NSTask alloc] init];
task.executableURL = [NSURL fileURLWithPath:@"/usr/local/bin/convert"];
task.arguments = @[path, @"thumbnail.png"];
[task launchAndReturnError:nil];
```

### `template-injection`

```python before
@app.route("/hello")
def hello():
    return render_template_string("<h1>Hello " + request.args["name"] + "</h1>")
```

```python after
@app.route("/hello")
def hello():
    return render_template("hello.html", name=request.args["name"])
```

### `nosql-injection`

```typescript before
import { MongoClient } from "mongodb";

app.post("/login", async (req, res) => {
  const user = await users.findOne({ email: req.body.email });
});
```

```typescript after
import { MongoClient } from "mongodb";

app.post("/login", async (req, res) => {
  const user = await users.findOne({ email: String(req.body.email) });
});
```

### `jwt-verification-disabled`

```python before
claims = jwt.decode(token, options={"verify_signature": False})
```

```python after
claims = jwt.decode(token, SECRET_KEY, algorithms=["HS256"])
```

### `timing-unsafe-comparison`

```typescript before
import { createHmac } from "node:crypto";

export function verifyWebhook(body: string, signature: string): boolean {
  const expected = createHmac("sha256", SECRET).update(body).digest("hex");
  return signature === expected;
}
```

```typescript after
import { createHmac, timingSafeEqual } from "node:crypto";

export function verifyWebhook(body: string, signature: string): boolean {
  const expected = Buffer.from(createHmac("sha256", SECRET).update(body).digest("hex"));
  const given = Buffer.from(signature);
  return given.length === expected.length && timingSafeEqual(given, expected);
}
```

### `unsafe-deserialization`

```java before
ObjectInputStream input = new ObjectInputStream(socket.getInputStream());
Order order = (Order) input.readObject();
```

```java after
ObjectInputStream input = new ObjectInputStream(socket.getInputStream());
input.setObjectInputFilter(ObjectInputFilter.Config.createFilter("com.acme.Order;!*"));
Order order = (Order) input.readObject();
```

### `unlogged-security-failure`

```typescript before
try {
  await verifyToken(token);
} catch (error) {
  metrics.increment("auth.failure");
}
```

```typescript after
try {
  await verifyToken(token);
} catch (error) {
  logger.warn("Token verification failed", { error });
  throw error;
}
```

### `fail-open`

```typescript before
async function isAuthorized(token: string): Promise<boolean> {
  try {
    return await verifyToken(token);
  } catch (error) {
    return true;
  }
}
```

```typescript after
async function isAuthorized(token: string): Promise<boolean> {
  try {
    return await verifyToken(token);
  } catch (error) {
    logger.warn("Token verification failed", { error });
    return false;
  }
}
```

## Code quality

### `cyclomatic-complexity`

```typescript before
function shippingRate(order: Order): number {
  if (order.express) { /* … */ }
  if (order.weight > HEAVY) { /* … */ }
  // … 9 more if/else branches over country, size, and coupons
}
```

```typescript after
function shippingRate(order: Order): number {
  const base = BASE_RATES[order.country] ?? DEFAULT_RATE;
  return base * speedFactor(order) * weightFactor(order) - couponDiscount(order);
}
```

### `naming-convention`

```typescript before
function Calculate_Total(items: Item[]): number {
  return items.reduce((sum, item) => sum + item.price, 0);
}
```

```typescript after
function calculateTotal(items: Item[]): number {
  return items.reduce((sum, item) => sum + item.price, 0);
}
```

### `high-coupling`

```typescript before
// File: src/checkout.ts
import { cart } from "./cart";
import { tax } from "./tax";
// … 14 more imports: payments, email, inventory, analytics, …
```

```typescript after
// File: src/checkout.ts
import { cart } from "./cart";
import { pricing } from "./pricing";
import { fulfillment } from "./fulfillment";
```

### `switch-on-type-smell`

```typescript before
function area(shape: Shape): number {
  switch (shape.kind) {
    case "circle": return Math.PI * shape.r ** 2;
    case "square": return shape.side ** 2;
    case "rectangle": return shape.w * shape.h;
    case "triangle": return (shape.base * shape.h) / 2;
    case "ellipse": return Math.PI * shape.a * shape.b;
    case "rhombus": return (shape.p * shape.q) / 2;
    case "trapezoid": return ((shape.a + shape.b) * shape.h) / 2;
  }
}
```

```typescript after
interface Shape {
  area(): number;
}

function totalArea(shapes: Shape[]): number {
  return shapes.reduce((sum, shape) => sum + shape.area(), 0);
}
```

### `missing-documentation`

```swift before
public func total(of items: [Item]) -> Decimal {
    items.reduce(0) { $0 + $1.price }
}
```

```swift after
/// The sum of the items' prices, before tax.
public func total(of items: [Item]) -> Decimal {
    items.reduce(0) { $0 + $1.price }
}
```

### `god-class`

```typescript before
// File: src/app-manager.ts (12 imports)
export class AppManager {
  // … 24 members: users, orders, email, billing, caching, and logging
}
```

```typescript after
// File: src/users/user-service.ts
export class UserService { /* … */ }
// File: src/orders/order-service.ts
export class OrderService { /* … */ }
```

## Function shape and single-location smells

### `long-parameter-list`

```typescript before
function createUser(name: string, email: string, age: number, country: string, plan: Plan, referrer: string) {
  return db.users.insert({ name, email, age, country, plan, referrer });
}
```

```typescript after
interface NewUser { name: string; email: string; age: number; country: string; plan: Plan; referrer: string }

function createUser(user: NewUser) {
  return db.users.insert(user);
}
```

### `boolean-parameter`

```typescript before
function renderProfile(user: User, compact: boolean): string {
  return compact ? user.name : `${user.name} (${user.email})`;
}
```

```typescript after
type ProfileLayout = "compact" | "full";

function renderProfile(user: User, layout: ProfileLayout): string {
  return layout === "compact" ? user.name : `${user.name} (${user.email})`;
}
```

### `lack-of-cohesion`

```typescript before
class Account {
  private balance = 0;
  private emails: string[] = [];
  private auditLog: string[] = [];
  deposit(amount: number) { this.balance += amount; }
  addEmail(email: string) { this.emails.push(email); }
  record(entry: string) { this.auditLog.push(entry); }
}
```

```typescript after
class Account {
  private balance = 0;
  deposit(amount: number) { this.balance += amount; }
}

class ContactList {
  private emails: string[] = [];
  addEmail(email: string) { this.emails.push(email); }
}
```

### `type-check-chain`

```typescript before
function describe(event: AppEvent): string {
  if (event instanceof Click) return `click at ${event.x}`;
  if (event instanceof KeyPress) return `key ${event.key}`;
  if (event instanceof Scroll) return `scroll by ${event.delta}`;
  return "unknown";
}
```

```typescript after
function describe(event: AppEvent): string {
  return event.describe();
}
```

### `too-many-methods`

```typescript before
class OrderService {
  create() { /* … */ }
  cancel() { /* … */ }
  // … 19 more: refunds, invoices, emails, exports
}
```

```typescript after
class OrderService {
  create() { /* … */ }
  cancel() { /* … */ }
}

class RefundService { /* … */ }
class InvoiceExporter { /* … */ }
```

### `too-many-fields`

```typescript before
class Order {
  id = "";
  street = "";
  city = "";
  zip = "";
  // … 12 more: card, totals, and shipping fields
}
```

```typescript after
class Order {
  id = "";
  shippingAddress = new Address();
  payment = new PaymentDetails();
  totals = new OrderTotals();
}
```

### `data-class`

```swift before
class Point {
    var x = 0.0
    var y = 0.0
}
```

```swift after
struct Point {
    var x = 0.0
    var y = 0.0
}
```

### `too-many-types`

```typescript before
// File: src/models.ts
export class Order {}
export class OrderLine {}
export class Invoice {}
export class Customer {}
export class Address {}
export class Coupon {}
```

```typescript after
// File: src/models/order.ts
export class Order {}
export class OrderLine {}
// File: src/models/customer.ts
export class Customer {}
export class Address {}
```

### `else-after-return`

```typescript before
function displayName(user?: User): string {
  if (!user) {
    return "Guest";
  } else {
    return user.name;
  }
}
```

```typescript after
function displayName(user?: User): string {
  if (!user) {
    return "Guest";
  }
  return user.name;
}
```

### `global-mutable-state`

```typescript before
let cache = new Map<string, User>();

export function cachedUser(id: string): User | undefined {
  return cache.get(id);
}
```

```typescript after
export class UserCache {
  private readonly entries = new Map<string, User>();

  get(id: string): User | undefined {
    return this.entries.get(id);
  }
}
```

### `long-message-chain`

```typescript before
const city = order.getCustomer().getAccount().getProfile().getAddress().getCity().trim();
```

```typescript after
const city = order.shippingCity();
```

### `test-without-assertions`

```typescript before
// File: src/order.test.ts
it("creates an order", () => {
  createOrder({ sku: "A1", quantity: 2 });
});
```

```typescript after
// File: src/order.test.ts
it("creates an order", () => {
  const order = createOrder({ sku: "A1", quantity: 2 });
  expect(order.lines).toHaveLength(1);
});
```

### `short-identifier`

```typescript before
function search(q: string, f: Filters): Result[] {
  return index.query(q, f);
}
```

```typescript after
function search(query: string, filters: Filters): Result[] {
  return index.query(query, filters);
}
```

### `negated-boolean-name`

```typescript before
const isNotReady = queue.length > 0;
if (!isNotReady) start();
```

```typescript after
const isReady = queue.length === 0;
if (isReady) start();
```

### `hungarian-notation`

```typescript before
const strName = user.name;
const arrItems = cart.items;
```

```typescript after
const name = user.name;
const items = cart.items;
```

### `duplicated-string-literal`

```typescript before
const userRequest = { type: "application/json", body: user };
const orderRequest = { type: "application/json", body: order };
const cartRequest = { type: "application/json", body: cart };
```

```typescript after
const JSON_TYPE = "application/json";
const userRequest = { type: JSON_TYPE, body: user };
const orderRequest = { type: JSON_TYPE, body: order };
const cartRequest = { type: JSON_TYPE, body: cart };
```

### `too-many-returns`

```typescript before
function shippingRate(country: string): number {
  if (country === "US") return 5;
  if (country === "CA") return 8;
  if (country === "MX") return 9;
  if (country === "GB") return 12;
  return 20;
}
```

```typescript after
const RATES: Record<string, number> = { US: 5, CA: 8, MX: 9, GB: 12 };
const DEFAULT_RATE = 20;

function shippingRate(country: string): number {
  return RATES[country] ?? DEFAULT_RATE;
}
```

### `cognitive-complexity`

```typescript before
function firstOverdue(accounts: Account[], today: Date): Invoice | null {
  for (const account of accounts) {
    if (account.active) {
      for (const invoice of account.invoices) {
        if (invoice.due < today && !invoice.paid) {
          if (invoice.amount > 0 || invoice.fees > 0) {
            return invoice;
          }
        }
      }
    }
  }
  return null;
}
```

```typescript after
function isOverdue(invoice: Invoice, today: Date): boolean {
  return invoice.due < today && !invoice.paid && (invoice.amount > 0 || invoice.fees > 0);
}

function firstOverdue(accounts: Account[], today: Date): Invoice | null {
  const invoices = accounts.filter((account) => account.active).flatMap((account) => account.invoices);
  return invoices.find((invoice) => isOverdue(invoice, today)) ?? null;
}
```

### `nesting-depth`

```typescript before
function notify(users: User[]): void {
  for (const user of users) {
    if (user.active) {
      for (const device of user.devices) {
        if (device.pushEnabled) {
          if (device.token) {
            push(device.token);
          }
        }
      }
    }
  }
}
```

```typescript after
function notify(users: User[]): void {
  const devices = users.filter((user) => user.active).flatMap((user) => user.devices);
  for (const device of devices) {
    if (device.pushEnabled && device.token) push(device.token);
  }
}
```

### `nested-ternary`

```typescript before
const label = count === 0 ? "none" : count === 1 ? "one" : "many";
```

```typescript after
function countLabel(count: number): string {
  if (count === 0) return "none";
  return count === 1 ? "one" : "many";
}
```

### `unreachable-code`

```typescript before
function total(items: Item[]): number {
  return sum(items);
  logger.debug("computed total");
}
```

```typescript after
function total(items: Item[]): number {
  logger.debug("computing total");
  return sum(items);
}
```

### `magic-number`

```typescript before
setTimeout(retry, 3000);
```

```typescript after
const RETRY_DELAY_MS = 3000;
setTimeout(retry, RETRY_DELAY_MS);
```

### `force-unwrap`

```swift before
func greet(_ users: [User]) -> String {
    "Hello, \(users.first!.name)"
}
```

```swift after
func greet(_ users: [User]) -> String {
    guard let user = users.first else { return "Hello" }
    return "Hello, \(user.name)"
}
```

### `force-try`

```swift before
func loadSettings(from url: URL) -> Data {
    try! Data(contentsOf: url)
}
```

```swift after
func loadSettings(from url: URL) throws -> Data {
    try Data(contentsOf: url)
}
```

### `force-cast`

```swift before
let cell = tableView.dequeueReusableCell(withIdentifier: "Order") as! OrderCell
```

```swift after
guard let cell = tableView.dequeueReusableCell(withIdentifier: "Order") as? OrderCell else {
    return UITableViewCell()
}
```

### `implicitly-unwrapped-optional`

```swift before
final class Uploader {
    var session: URLSession!
}
```

```swift after
final class Uploader {
    let session: URLSession

    init(session: URLSession) {
        self.session = session
    }
}
```

### `non-null-assertion`

```typescript before
const user = users.find((candidate) => candidate.id === id)!;
return user.name;
```

```typescript after
const user = users.find((candidate) => candidate.id === id);
if (!user) throw new NotFoundError(`No user ${id}`);
return user.name;
```

### `explicit-any`

```typescript before
function parseEvent(payload: any): AppEvent {
  return { type: payload.type, at: new Date(payload.at) };
}
```

```typescript after
function parseEvent(payload: unknown): AppEvent {
  const { type, at } = EventSchema.parse(payload);
  return { type, at: new Date(at) };
}
```

### `unused-private-symbol`

```swift before
struct Cart {
    var items: [Item]

    private func legacyTotal() -> Int {
        items.count
    }
}
```

```swift after
struct Cart {
    var items: [Item]
}
```

### `unused-import`

```typescript before
import { format } from "date-fns";
import { db } from "./db";

export const orders = () => db.orders;
```

```typescript after
import { db } from "./db";

export const orders = () => db.orders;
```

### `unused-parameter`

```typescript before
export function greet(name: string, locale: string): string {
  return `Hello, ${name}`;
}
```

```typescript after
export function greet(name: string): string {
  return `Hello, ${name}`;
}
```

### `large-type`

```swift before
final class CheckoutViewModel {
    // … 420 logical lines: cart, payment, shipping, and analytics state
}
```

```swift after
final class CheckoutViewModel {
    let cart: CartModel
    let payment: PaymentModel
    let shipping: ShippingModel
}
```

### `long-closure`

```typescript before
button.addEventListener("click", async () => {
  const form = readForm();
  // … 25 more lines: validate, submit, render the result
});
```

```typescript after
button.addEventListener("click", submitOrderForm);
```

### `long-boolean-expression`

```typescript before
if (user && user.active && !user.banned && user.verified && user.age >= ADULT_AGE) {
  allowPurchase(user);
}
```

```typescript after
const isInGoodStanding = user?.active && !user.banned;
const isEligible = user?.verified && user.age >= ADULT_AGE;
if (isInGoodStanding && isEligible) {
  allowPurchase(user);
}
```

### `too-many-locals`

```typescript before
function invoiceTotals(order: Order): Totals {
  const subtotal = sum(order.lines);
  const discount = couponDiscount(order);
  // … 10 more locals: tax, shipping, fees, rounding, …
}
```

```typescript after
function invoiceTotals(order: Order): Totals {
  const subtotal = sum(order.lines) - couponDiscount(order);
  return { subtotal, tax: taxFor(order, subtotal), shipping: shippingFor(order) };
}
```

### `too-many-generic-parameters`

```typescript before
class Repository<Entity, Key, Filter, Sort, Cursor> {
  find(filter: Filter, sort: Sort, after?: Cursor): Entity[] { /* … */ }
}
```

```typescript after
interface Query<Filter, Sort> { filter: Filter; sort: Sort; after?: string }

class Repository<Entity, Key, Filter, Sort> {
  find(query: Query<Filter, Sort>): Entity[] { /* … */ }
}
```

### `long-identifier`

```typescript before
const numberOfMillisecondsToWaitBeforeRetryingAFailedRequest = 3000;
```

```typescript after
const retryDelayMs = 3000;
```

### `boolean-name-prefix`

```typescript before
let loading = false;
let visible = true;
```

```typescript after
let isLoading = false;
let isVisible = true;
```

### `type-in-name`

```typescript before
const userList: User[] = await fetchUsers();
```

```typescript after
const users: User[] = await fetchUsers();
```

### `file-name-mismatch`

```typescript before
// File: src/helpers.ts
export class PriceFormatter {
  format(cents: number): string { return `$${(cents / 100).toFixed(2)}`; }
}
```

```typescript after
// File: src/price-formatter.ts
export class PriceFormatter {
  format(cents: number): string { return `$${(cents / 100).toFixed(2)}`; }
}
```

### `npath-complexity`

```typescript before
function badges(user: User): string[] {
  const result: string[] = [];
  if (user.admin) result.push("admin");
  if (user.verified) result.push("verified");
  if (user.premium) result.push("premium");
  if (user.beta) result.push("beta");
  if (user.mentor) result.push("mentor");
  if (user.staff) result.push("staff");
  if (user.partner) result.push("partner");
  if (user.donor) result.push("donor");
  return result;
}
```

```typescript after
const BADGES = ["admin", "verified", "premium", "beta", "mentor", "staff", "partner", "donor"] as const;

function badges(user: User): string[] {
  return BADGES.filter((badge) => user[badge]);
}
```

### `maintainability-index`

```typescript before
function reconcile(ledger: Ledger, bank: Statement): Report {
  // … 180 lines of nested loops, branches, and arithmetic in one body
}
```

```typescript after
function reconcile(ledger: Ledger, bank: Statement): Report {
  const pairs = matchTransactions(ledger.entries, bank.lines);
  return summarize(pairs, unmatched(ledger, pairs), unmatched(bank, pairs));
}
```

### `halstead-complexity`

```typescript before
function score(a: Stats): number {
  return (a.w * 3 + a.d) / (a.w + a.d + a.l) * 100 - (a.ga - a.gf) * 0.5 + (a.h ? 2 : 0) /* … 40 more terms */;
}
```

```typescript after
function score(stats: Stats): number {
  return pointsShare(stats) - goalPenalty(stats) + homeBonus(stats);
}
```

### `arrow-code`

```typescript before
function ship(order?: Order): void {
  if (order) {
    if (order.paid) {
      if (order.address) {
        dispatch(order);
      }
    }
  }
}
```

```typescript after
function ship(order?: Order): void {
  if (!order || !order.paid || !order.address) return;
  dispatch(order);
}
```

### `too-many-loop-jumps`

```typescript before
function publishAll(posts: Post[], stopId: string): void {
  for (const post of posts) {
    if (!post) continue;
    if (post.deleted) continue;
    if (post.draft) continue;
    if (post.id === stopId) break;
    publish(post);
  }
}
```

```typescript after
function publishAll(posts: Post[], stopId: string): void {
  const end = posts.findIndex((post) => post?.id === stopId);
  const candidates = end < 0 ? posts : posts.slice(0, end);
  candidates.filter((post) => post && !post.deleted && !post.draft).forEach(publish);
}
```

### `recursion-without-base-case`

```typescript before
function countdown(n: number): void {
  render(n);
  countdown(n - 1);
}
```

```typescript after
function countdown(n: number): void {
  if (n < 0) return;
  render(n);
  countdown(n - 1);
}
```

### `weighted-methods`

```typescript before
class PricingEngine {
  quote(order: Order) { /* complexity 18 */ }
  discount(order: Order) { /* complexity 15 */ }
  // … 6 more methods, 60 branches in all
}
```

```typescript after
class PricingEngine {
  constructor(private readonly rules: PricingRule[]) {}
  quote(order: Order) { return this.rules.reduce((price, rule) => rule.apply(order, price), order.base); }
}
```

### `class-cohesion`

```typescript before
class Report {
  private title = "";
  private rows: Row[] = [];
  private footer = "";
  private theme = "light";
  setTitle(title: string) { this.title = title; }
  addRow(row: Row) { this.rows.push(row); }
  setFooter(footer: string) { this.footer = footer; }
  setTheme(theme: string) { this.theme = theme; }
}
```

```typescript after
class Report {
  private title = "";
  private rows: Row[] = [];
  constructor(title: string) { this.title = title; }
  addRow(row: Row) { this.rows.push(row); }
  summary() { return `${this.title}: ${this.rows.length} rows`; }
}
```

### `lazy-class`

```typescript before
class TaxCalculator {
  calculate(amount: number): number {
    return amount * TAX_RATE;
  }
}
```

```typescript after
function calculateTax(amount: number): number {
  return amount * TAX_RATE;
}
```

### `middle-man`

```typescript before
class OrderFacade {
  constructor(private readonly service: OrderService) {}
  create(order: Order) { return this.service.create(order); }
  cancel(id: string) { return this.service.cancel(id); }
  find(id: string) { return this.service.find(id); }
}
```

```typescript after
const orders = new OrderService(repository);
orders.create(order);
```

### `law-of-demeter`

```typescript before
function checkout(order: Order, amount: number): void {
  order.customer.wallet.card.charge(amount);
}
```

```typescript after
function checkout(order: Order, amount: number): void {
  order.customer.pay(amount);
}
```

### `coupling-between-objects`

```typescript before
class CheckoutController {
  // … uses Cart, Order, Invoice, Payment, Stripe, Mailer, Logger, Inventory, Coupon, Tax, Address, and Shipment
}
```

```typescript after
class CheckoutController {
  constructor(private readonly checkout: CheckoutService, private readonly receipts: ReceiptSender) {}
}
```

### `response-for-class`

```typescript before
class Dashboard {
  // … 12 methods calling 45 distinct methods on charts, users, billing, and cache
}
```

```typescript after
class Dashboard {
  constructor(private readonly panels: Panel[]) {}
  render() { return this.panels.map((panel) => panel.render()); }
}
```

### `feature-envy`

```typescript before
class LabelPrinter {
  label(customer: Customer): string {
    return `${customer.name}\n${customer.street}\n${customer.city} ${customer.zip}\n${customer.country}`;
  }
}
```

```typescript after
class Customer {
  mailingLabel(): string {
    return `${this.name}\n${this.street}\n${this.city} ${this.zip}\n${this.country}`;
  }
}
```

### `temporary-field`

```typescript before
class ReportBuilder {
  private total: number;
  build(rows: Row[]): string {
    this.total = sum(rows);
    return `Total: ${this.total}`;
  }
}
```

```typescript after
class ReportBuilder {
  build(rows: Row[]): string {
    const total = sum(rows);
    return `Total: ${total}`;
  }
}
```

### `command-query-separation`

```typescript before
class Cursor {
  private position = 0;
  moveTo(index: number): boolean {
    this.position = index;
    return this.position < this.length;
  }
}
```

```typescript after
class Cursor {
  private position = 0;
  moveTo(index: number): void {
    this.position = index;
  }
  isInRange(): boolean {
    return this.position < this.length;
  }
}
```

### `tell-dont-ask`

```typescript before
function withdraw(account: Account, amount: number): void {
  if (account.balance >= amount) {
    account.balance -= amount;
  }
}
```

```typescript after
function withdraw(account: Account, amount: number): void {
  account.withdraw(amount);
}
```

### `primitive-obsession`

```typescript before
function transfer(fromAccountId: string, toAccountId: string, amount: number, currency: string): void {
  ledger.move(fromAccountId, toAccountId, amount, currency);
}
```

```typescript after
function transfer(from: AccountId, to: AccountId, amount: Money): void {
  ledger.move(from, to, amount);
}
```

### `incomplete-documentation`

```typescript before
/**
 * Charges a card.
 * @param amount The amount, in cents.
 */
function charge(card: Card, amount: number): Receipt {
  return gateway.charge(card, amount);
}
```

```typescript after
/**
 * Charges a card.
 * @param card The card to charge.
 * @param amount The amount, in cents.
 * @returns The gateway's receipt.
 */
function charge(card: Card, amount: number): Receipt {
  return gateway.charge(card, amount);
}
```

### `stale-documentation`

```typescript before
/**
 * Sends a welcome email.
 * @param user The new user.
 */
function sendWelcome(customer: Customer): void {
  mailer.send(customer.email, WELCOME_TEMPLATE);
}
```

```typescript after
/**
 * Sends a welcome email.
 * @param customer The new customer.
 */
function sendWelcome(customer: Customer): void {
  mailer.send(customer.email, WELCOME_TEMPLATE);
}
```

### `oversized-test`

```typescript before
// File: src/checkout.test.ts
it("checks out", () => {
  // … 80 lines and 25 expectations covering tax, coupons, shipping, and receipts
});
```

```typescript after
// File: src/checkout.test.ts
it("adds tax to the subtotal", () => { /* … */ });
it("applies a coupon before tax", () => { /* … */ });
it("emails a receipt", () => { /* … */ });
```

## Per-language extras

### `shell-unquoted-variable`

```bash before
cp $source $destination
```

```bash after
cp "$source" "$destination"
```

### `shell-eval-usage`

```bash before
command="git log --oneline $range"
eval "$command"
```

```bash after
command=(git log --oneline "$range")
"${command[@]}"
```

### `shell-debug-trace`

```bash before
set -euxo pipefail
```

```bash after
set -euo pipefail
```

### `shell-unchecked-cd`

```bash before
cd "$build_dir"
rm -rf ./*
```

```bash after
cd "$build_dir" || exit 1
rm -rf ./*
```

### `python-bare-except`

```python before
try:
    config = load_config(path)
except:
    config = DEFAULTS
```

```python after
try:
    config = load_config(path)
except FileNotFoundError:
    config = DEFAULTS
```

### `python-mutable-default-arg`

```python before
def add_tag(tag, tags=[]):
    tags.append(tag)
    return tags
```

```python after
def add_tag(tag, tags=None):
    tags = [] if tags is None else tags
    tags.append(tag)
    return tags
```

### `python-debug-print`

```python before
def load_user(user_id):
    user = db.get(user_id)
    print(f"loaded {user}")
    return user
```

```python after
def load_user(user_id):
    user = db.get(user_id)
    logger.debug("loaded %s", user)
    return user
```

### `python-eval-exec`

```python before
value = eval(request.args["value"])
```

```python after
value = ast.literal_eval(request.args["value"])
```

### `python-unsafe-deserialization`

```python before
order = pickle.loads(request.data)
```

```python after
order = json.loads(request.data)
```

### `python-shell-injection`

```python before
subprocess.run(f"convert {path} thumbnail.png", shell=True)
```

```python after
subprocess.run(["convert", path, "thumbnail.png"], check=True)
```

### `skipped-test`

```typescript before
// File: src/refund.test.ts
it.skip("refunds a cancelled order", async () => {
  expect(await refund(cancelledOrder)).toEqual({ status: "refunded" });
});
```

```typescript after
// File: src/refund.test.ts
it("refunds a cancelled order", async () => {
  expect(await refund(cancelledOrder)).toEqual({ status: "refunded" });
});
```

### `js-console-log`

```typescript before
const order = await createOrder(cart);
console.log("created order", order);
```

```typescript after
const order = await createOrder(cart);
logger.debug("created order", { orderId: order.id });
```

### `js-loose-equality`

```typescript before
if (response.status == 200) {
  render(response.body);
}
```

```typescript after
if (response.status === 200) {
  render(response.body);
}
```

### `ts-ignore-without-reason`

```typescript before
// @ts-ignore
client.request({ timeout: 5000 });
```

```typescript after
// @ts-expect-error -- the SDK's types omit `timeout` until v5
client.request({ timeout: 5000 });
```

### `ts-double-cast`

```typescript before
const user = payload as unknown as User;
```

```typescript after
const user = UserSchema.parse(payload);
```

### `js-var`

```typescript before
var attempts = 0;
```

```typescript after
let attempts = 0;
```

### `js-eval`

```typescript before
const settings = eval("(" + text + ")");
```

```typescript after
const settings = JSON.parse(text);
```

### `js-raw-html`

```typescript before
commentElement.innerHTML = comment.body;
```

```typescript after
commentElement.textContent = comment.body;
```

### `js-shell-injection`

```typescript before
execSync(`git checkout ${branch}`);
```

```typescript after
execFileSync("git", ["checkout", branch]);
```

### `ts-prefer-union-type`

```typescript before
enum Status {
  Active = "active",
  Archived = "archived",
}
```

```typescript after
type Status = "active" | "archived";
```

### `swift-fatal-error`

```swift before
func status(from raw: String) -> Status {
    guard let status = Status(rawValue: raw) else { fatalError("Unknown status \(raw)") }
    return status
}
```

```swift after
func status(from raw: String) throws -> Status {
    guard let status = Status(rawValue: raw) else { throw ParseError.unknownStatus(raw) }
    return status
}
```

### `swift-precondition`

```swift before
func reserve(_ quantity: Int) {
    precondition(quantity > 0, "quantity must be positive")
    stock -= quantity
}
```

```swift after
func reserve(_ quantity: Int) throws {
    guard quantity > 0 else { throw StockError.invalidQuantity(quantity) }
    stock -= quantity
}
```

### `fire-and-forget-task`

```swift before
func viewDidAppear() {
    Task { await model.refresh() }
}
```

```swift after
func viewDidAppear() {
    refreshTask = Task { await model.refresh() }
}

func viewDidDisappear() {
    refreshTask?.cancel()
}
```

### `swift-unchecked-sendable`

```swift before
final class ImageCache: @unchecked Sendable {
    var images: [URL: Data] = [:]
}
```

```swift after
actor ImageCache {
    var images: [URL: Data] = [:]
}
```

### `swift-debug-print`

```swift before
func load() async throws -> [Item] {
    let items = try await api.items()
    print("Loaded \(items.count) items")
    return items
}
```

```swift after
func load() async throws -> [Item] {
    let items = try await api.items()
    logger.debug("Loaded \(items.count) items")
    return items
}
```

### `swift-discarded-try`

```swift before
try? FileManager.default.removeItem(at: cacheURL)
```

```swift after
do {
    try FileManager.default.removeItem(at: cacheURL)
} catch {
    logger.error("Couldn't clear the cache: \(error)")
}
```

### `swift-main-sync`

```swift before
DispatchQueue.main.sync {
    titleLabel.text = title
}
```

```swift after
DispatchQueue.main.async {
    titleLabel.text = title
}
```

### `swift-semaphore-wait`

```swift before
let semaphore = DispatchSemaphore(value: 0)
var profile: Profile?
client.fetchProfile { result in profile = result; semaphore.signal() }
semaphore.wait()
```

```swift after
let profile = await client.fetchProfile()
```

### `objc-debug-log`

```objc before
NSLog(@"Loaded %@", items);
```

```objc after
os_log_debug(OS_LOG_DEFAULT, "Loaded %{public}@", items);
```

### `c-gets-usage`

```c before
char name[64];
gets(name);
```

```c after
char name[64];
fgets(name, sizeof name, stdin);
```

### `c-unsafe-string-function`

```c before
char path[PATH_MAX];
strcpy(path, directory);
strcat(path, "/config.ini");
```

```c after
char path[PATH_MAX];
snprintf(path, sizeof path, "%s/config.ini", directory);
```

### `c-debug-print`

```c before
int total = sum(items, count);
printf("DEBUG: total=%d\n", total);
return total;
```

```c after
int total = sum(items, count);
return total;
```

### `c-command-injection`

```c before
void list_folder(const char *folder) {
    char command[256];
    snprintf(command, sizeof command, "ls %s", folder);
    system(command);
}
```

```c after
void list_folder(const char *folder) {
    pid_t pid = fork();
    if (pid == 0) {
        execlp("ls", "ls", "--", folder, (char *)NULL);
        _exit(EXIT_FAILURE);
    }
    waitpid(pid, NULL, 0);
}
```

### `c-format-string`

```c before
void log_message(FILE *log, const char *message) {
    fprintf(log, message);
}
```

```c after
void log_message(FILE *log, const char *message) {
    fprintf(log, "%s", message);
}
```

### `powershell-invoke-expression`

```powershell before
Invoke-Expression "git checkout $Branch"
```

```powershell after
& git checkout $Branch
```

### `powershell-command-injection`

```powershell before
cmd /c "del /q $TempFolder"
```

```powershell after
Remove-Item -Path $TempFolder -Recurse -Force
```

### `powershell-plaintext-password`

```powershell before
$Password = ConvertTo-SecureString "Summer2026!" -AsPlainText -Force
```

```powershell after
$Password = Read-Host -Prompt "Password" -AsSecureString
```

### `cpp-raw-new-delete`

```cpp before
Widget* widget = new Widget(config);
widget->render();
delete widget;
```

```cpp after
auto widget = std::make_unique<Widget>(config);
widget->render();
```

### `cpp-using-namespace-std`

```cpp before
#include <string>
using namespace std;

string greeting(const string& name) { return "Hello, " + name; }
```

```cpp after
#include <string>

std::string greeting(const std::string& name) { return "Hello, " + name; }
```

### `java-generic-exception-catch`

```java before
try {
    Files.writeString(path, report);
} catch (Exception e) {
    log.error("Couldn't write the report", e);
}
```

```java after
try {
    Files.writeString(path, report);
} catch (IOException e) {
    log.error("Couldn't write the report", e);
}
```

### `java-print-stack-trace`

```java before
try {
    orders.save(order);
} catch (IOException e) {
    e.printStackTrace();
}
```

```java after
try {
    orders.save(order);
} catch (IOException e) {
    log.error("Couldn't save order {}", order.id(), e);
}
```

### `java-system-out`

```java before
orders.save(order);
System.out.println("Saved order " + order.id());
```

```java after
orders.save(order);
log.info("Saved order {}", order.id());
```

### `java-command-execution`

```java before
Process process = Runtime.getRuntime().exec("git log --oneline " + ref);
```

```java after
Process process = new ProcessBuilder("git", "log", "--oneline", ref).start();
```

### `java-xxe`

```java before
Document parse(InputStream input) throws Exception {
    DocumentBuilderFactory factory = DocumentBuilderFactory.newInstance();
    return factory.newDocumentBuilder().parse(input);
}
```

```java after
Document parse(InputStream input) throws Exception {
    DocumentBuilderFactory factory = DocumentBuilderFactory.newInstance();
    factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true);
    return factory.newDocumentBuilder().parse(input);
}
```

### `go-discarded-return-value`

```go before
_ = removeTempFiles(dir)
```

```go after
if err := removeTempFiles(dir); err != nil {
	return fmt.Errorf("remove temp files in %s: %w", dir, err)
}
```

### `go-panic-usage`

```go before
func loadConfig(path string) Config {
	data, err := os.ReadFile(path)
	if err != nil {
		panic(err)
	}
	return parse(data)
}
```

```go after
func loadConfig(path string) (Config, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return Config{}, fmt.Errorf("read config %s: %w", path, err)
	}
	return parse(data), nil
}
```

### `go-debug-print`

```go before
user, err := store.User(id)
fmt.Println("loaded user", user)
```

```go after
user, err := store.User(id)
slog.Debug("loaded user", "id", user.ID)
```

### `go-shell-injection`

```go before
cmd := exec.Command("sh", "-c", "git checkout "+branch)
```

```go after
cmd := exec.Command("git", "checkout", branch)
```

### `sql-select-star`

```sql before
SELECT * FROM orders WHERE customer_id = 42;
```

```sql after
SELECT id, total, created_at FROM orders WHERE customer_id = 42;
```

### `sql-missing-where`

```sql before
DELETE FROM sessions;
```

```sql after
DELETE FROM sessions WHERE expires_at < NOW();
```

### `sql-broad-grant`

```sql before
GRANT ALL PRIVILEGES ON orders TO reporting;
```

```sql after
GRANT SELECT ON orders TO reporting;
```

### `sql-nested-subquery`

```sql before
SELECT name FROM customers WHERE id IN (
  SELECT customer_id FROM orders WHERE id IN (
    SELECT order_id FROM items WHERE product_id IN (
      SELECT id FROM products WHERE id IN (SELECT product_id FROM recalls)
    )
  )
);
```

```sql after
WITH recalled_orders AS (
  SELECT i.order_id FROM items i JOIN recalls r ON r.product_id = i.product_id
)
SELECT c.name FROM customers c
JOIN orders o ON o.customer_id = c.id
WHERE o.id IN (SELECT order_id FROM recalled_orders);
```

### `swift-shell-injection`

```swift before
let process = Process()
process.executableURL = URL(fileURLWithPath: "/bin/sh")
process.arguments = ["-c", "git checkout \(branch)"]
```

```swift after
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
process.arguments = ["checkout", branch]
```

### `insecure-random`

```typescript before
const resetToken = Math.random().toString(36).slice(2);
```

```typescript after
const resetToken = randomBytes(32).toString("hex");
```

### `go-unwrapped-error`

```go before
data, err := os.ReadFile(path)
if err != nil {
	return err
}
```

```go after
data, err := os.ReadFile(path)
if err != nil {
	return fmt.Errorf("read config %s: %w", path, err)
}
```

### `go-unmanaged-goroutine`

```go before
func processAll(jobs []Job) {
	for _, job := range jobs {
		go process(job)
	}
}
```

```go after
func processAll(jobs []Job) {
	var wg sync.WaitGroup
	for _, job := range jobs {
		wg.Add(1)
		go func() { defer wg.Done(); process(job) }()
	}
	wg.Wait()
}
```

### `cpp-debug-print`

```cpp before
std::cout << "DEBUG: size=" << items.size() << std::endl;
```

```cpp after
spdlog::debug("size={}", items.size());
```

### `powershell-debug-leftover`

```powershell before
Set-PSDebug -Trace 1
Copy-Item -Path $Source -Destination $Destination
```

```powershell after
Copy-Item -Path $Source -Destination $Destination
```

### `rust-unwrap`

```rust before
pub fn load_config(path: &Path) -> Config {
    let text = fs::read_to_string(path).unwrap();
    toml::from_str(&text).unwrap()
}
```

```rust after
pub fn load_config(path: &Path) -> Result<Config, ConfigError> {
    let text = fs::read_to_string(path)?;
    Ok(toml::from_str(&text)?)
}
```

### `rust-unsafe-without-safety-comment`

```rust before
pub fn first(values: &[u32]) -> u32 {
    assert!(!values.is_empty());
    unsafe { *values.get_unchecked(0) }
}
```

```rust after
pub fn first(values: &[u32]) -> u32 {
    assert!(!values.is_empty());
    // SAFETY: the assert above guarantees index 0 is in bounds.
    unsafe { *values.get_unchecked(0) }
}
```

### `rust-todo-macro`

```rust before
pub fn refund(&self, order: &Order) -> Result<(), BillingError> {
    todo!()
}
```

```rust after
pub fn refund(&self, order: &Order) -> Result<(), BillingError> {
    Err(BillingError::Unsupported("refunds"))
}
```

### `rust-debug-print`

```rust before
pub fn total(subtotal: u64, tax: u64) -> u64 {
    dbg!(subtotal + tax)
}
```

```rust after
pub fn total(subtotal: u64, tax: u64) -> u64 {
    subtotal + tax
}
```

### `rust-panic`

```rust before
pub fn parse_port(text: &str) -> u16 {
    text.parse().unwrap_or_else(|_| panic!("invalid port {text}"))
}
```

```rust after
pub fn parse_port(text: &str) -> Result<u16, ConfigError> {
    text.parse().map_err(|_| ConfigError::InvalidPort(text.to_owned()))
}
```

### `rust-shell-injection`

```rust before
Command::new("sh").arg("-c").arg(format!("git checkout {branch}")).status()?;
```

```rust after
Command::new("git").args(["checkout", branch]).status()?;
```

### `php-debug-output`

```php before
<?php
$order = $orders->find($id);
var_dump($order);
```

```php after
<?php
$order = $orders->find($id);
$logger->debug('Loaded order', ['id' => $id]);
```

### `php-eval`

```php before
<?php
$double = create_function('$x', 'return $x * 2;');
```

```php after
<?php
$double = fn ($x) => $x * 2;
```

### `php-error-suppression`

```php before
<?php
$contents = @file_get_contents($path);
```

```php after
<?php
$contents = file_get_contents($path);
if ($contents === false) {
    throw new RuntimeException("Couldn't read $path");
}
```

### `php-extract`

```php before
<?php
extract($_POST);
```

```php after
<?php
$name = $_POST['name'] ?? '';
$email = $_POST['email'] ?? '';
```

### `php-loose-comparison`

```php before
<?php
if ($token == $expectedToken) {
    approve($request);
}
```

```php after
<?php
if (hash_equals($expectedToken, $token)) {
    approve($request);
}
```

### `php-shell-injection`

```php before
<?php
exec("convert $path thumbnail.png");
```

```php after
<?php
exec('convert ' . escapeshellarg($path) . ' thumbnail.png');
```

### `php-weak-password-hash`

```php before
<?php
$hash = md5($password);
```

```php after
<?php
$hash = password_hash($password, PASSWORD_DEFAULT);
```

### `groovy-debug-print`

```groovy before
class OrderService {
    Order load(String id) {
        def order = repository.find(id)
        println "Loaded order ${id}"
        order
    }
}
```

```groovy after
@Slf4j
class OrderService {
    Order load(String id) {
        def order = repository.find(id)
        log.debug('Loaded order {}', id)
        order
    }
}
```

### `groovy-eval`

```groovy before
def total = Eval.x(order, rule.expression)
```

```groovy after
def total = pricingRules[rule.name].call(order)
```

### `groovy-command-execution`

```groovy before
def history = "git log --oneline ${ref}".execute().text
```

```groovy after
def history = ['git', 'log', '--oneline', ref].execute().text
```

### `jenkins-sh-interpolation`

```groovy before
withCredentials([string(credentialsId: 'deploy-token', variable: 'TOKEN')]) {
    sh "curl -H 'Authorization: Bearer ${TOKEN}' https://deploy.example.com/hook"
}
```

```groovy after
withCredentials([string(credentialsId: 'deploy-token', variable: 'TOKEN')]) {
    sh 'curl -H "Authorization: Bearer $TOKEN" https://deploy.example.com/hook'
}
```

## C style

### `c-cpp-comment`

```c before
int retries = 3; // give up after three tries
```

```c after
int retries = 3; /* give up after three tries */
```

### `c-else-placement`

```c before
if (ready) {
    start();
}
else {
    wait_for_input();
}
```

```c after
if (ready) {
    start();
} else {
    wait_for_input();
}
```

### `c-call-paren-spacing`

```c before
size_t length = strlen (name);
```

```c after
size_t length = strlen(name);
```

### `c-explicit-null-comparison`

```c before
if (buffer != NULL) {
    release(buffer);
}
```

```c after
if (buffer) {
    release(buffer);
}
```

### `c-assignment-in-condition`

```c before
if (fd = open_log(path)) {
    write_header(fd);
}
```

```c after
fd = open_log(path);
if (fd) {
    write_header(fd);
}
```

### `c-one-statement-per-line`

```c before
if (!queue) return -1;
```

```c after
if (!queue)
    return -1;
```

### `c-operator-spacing`

```c before
int total(int count) {
    return count*2+1;
}
```

```c after
int total(int count) {
    return count * 2 + 1;
}
```

### `c-cast-spacing`

```c before
unsigned char low = (unsigned char) value;
```

```c after
unsigned char low = (unsigned char)value;
```

### `c-parenthesized-return`

```c before
int width(const struct box *box) {
    return (box->right - box->left);
}
```

```c after
int width(const struct box *box) {
    return box->right - box->left;
}
```

### `c-sizeof-parens`

```c before
void reset(struct state *state) {
    memset(state, 0, sizeof *state);
}
```

```c after
void reset(struct state *state) {
    memset(state, 0, sizeof(*state));
}
```

### `c-typedef-struct`

```c before
typedef struct session {
    int id;
} session_t;

void close_session(session_t *session);
```

```c after
struct session {
    int id;
};

void close_session(struct session *session);
```

### `c-os-ifdef`

```c before
#ifdef _WIN32
#include <winsock2.h>
#endif
```

```c after
#ifdef HAVE_WINSOCK2_H
#include <winsock2.h>
#endif
```

### `c-banned-format-specifier`

```c before
void count_bytes(const char *text, int *written) {
    printf("%s%n", text, written);
}
```

```c after
void count_bytes(const char *text, int *written) {
    *written = printf("%s", text);
}
```

## Project rules

### `import-cycle`

```typescript before
// File: src/orders.ts
import { Customer } from "./customers";
// File: src/customers.ts
import { Order } from "./orders";
```

```typescript after
// File: src/orders.ts
import { Customer } from "./types";
// File: src/customers.ts
import { Order } from "./types";
```

### `layer-violation`

```typescript before
// File: src/domain/order.ts, with "layers": ["src/ui/**", "src/domain/**"]
import { showToast } from "../ui/toast";
```

```typescript after
// File: src/domain/order.ts
import type { Notifier } from "./notifier";
```

### `unused-export`

```typescript before
// File: src/format.ts
export function formatPrice(cents: number): string { /* … */ }
export function legacyFormat(cents: number): string { /* … */ }
```

```typescript after
// File: src/format.ts
export function formatPrice(cents: number): string { /* … */ }
```

### `high-fan-out`

```typescript before
// File: src/app.ts
import { users } from "./users";
import { orders } from "./orders";
// … 15 more imports from the project
```

```typescript after
// File: src/app.ts
import { routes } from "./routes";
import { services } from "./services";
```

### `hub-module`

```typescript before
// File: src/utils.ts, imported by 42 files
export function formatPrice() { /* … */ }
export function parseDate() { /* … */ }
export function retry() { /* … */ }
```

```typescript after
// File: src/money/format-price.ts
export function formatPrice() { /* … */ }
// File: src/dates/parse-date.ts
export function parseDate() { /* … */ }
```

### `unstable-dependency`

```typescript before
// File: src/core/money.ts, imported by 30 files
import { experimentFlags } from "../experiments/flags";
```

```typescript after
// File: src/core/money.ts
export interface CurrencyOptions { roundHalfEven: boolean }
```

### `missing-test-file`

```text before
src/pricing.ts
```

```text after
src/pricing.ts
src/pricing.test.ts
```

### `unused-public-symbol`

```swift before
// File: Sources/Billing/Invoice.swift
public func legacyInvoiceNumber(for order: Order) -> String {
    "INV-\(order.id)"
}
```

```swift after
// File: Sources/Billing/Invoice.swift
func legacyInvoiceNumber(for order: Order) -> String {
    "INV-\(order.id)"
}
```

### `duplicate-code`

```typescript before
// File: src/users.ts
const response = await fetch(`${API}/users`, { headers: authHeaders() });
if (!response.ok) throw new HttpError(response.status);
// File: src/orders.ts
const response = await fetch(`${API}/orders`, { headers: authHeaders() });
if (!response.ok) throw new HttpError(response.status);
```

```typescript after
// File: src/api.ts
export async function get(path: string): Promise<Response> {
  const response = await fetch(`${API}${path}`, { headers: authHeaders() });
  if (!response.ok) throw new HttpError(response.status);
  return response;
}
```

### `hotspot`

```typescript before
// File: src/checkout.ts, changed in 48 commits this half-year
export function checkout(cart: Cart): Receipt {
  // … cyclomatic complexity 35: every new payment method adds a branch here
}
```

```typescript after
// File: src/checkout.ts
export function checkout(cart: Cart): Receipt {
  return paymentMethods[cart.paymentMethod].charge(cart);
}
```

### `change-coupling`

```typescript before
// File: src/invoice.ts
const VAT_RATE = 0.2;
// File: src/receipt.ts
const VAT_RATE = 0.2;
```

```typescript after
// File: src/tax.ts
export const VAT_RATE = 0.2;
// File: src/invoice.ts
import { VAT_RATE } from "./tax";
```

### `single-author-file`

```text before
# .github/CODEOWNERS
src/billing/  @dana
```

```text after
# .github/CODEOWNERS
src/billing/  @dana @sam
```

### `divergent-change`

```typescript before
// File: src/user.ts: changes with billing, with email, and with auth
export class User {
  chargeCard() { /* … */ }
  sendNewsletter() { /* … */ }
  resetPassword() { /* … */ }
}
```

```typescript after
// File: src/billing/charge-user.ts
export function chargeUser(user: User) { /* … */ }
// File: src/email/newsletter.ts
export function sendNewsletter(user: User) { /* … */ }
```

### `shotgun-surgery`

```typescript before
// File: src/cart.ts
const FREE_SHIPPING_OVER = 50;
// File: src/checkout.ts
const FREE_SHIPPING_OVER = 50;
// File: src/banner.ts
const FREE_SHIPPING_OVER = 50;
```

```typescript after
// File: src/shipping-policy.ts
export const FREE_SHIPPING_OVER = 50;
export const qualifiesForFreeShipping = (total: number) => total >= FREE_SHIPPING_OVER;
```

### `deep-inheritance`

```typescript before
class Component {}
class View extends Component {}
class Control extends View {}
class Button extends Control {}
class IconButton extends Button {}
class ToolbarIconButton extends IconButton {}
```

```typescript after
class Button {
  constructor(private readonly icon?: Icon, private readonly placement?: Placement) {}
}
```

### `many-subclasses`

```typescript before
class Notification {}
class EmailNotification extends Notification {}
class SmsNotification extends Notification {}
// … 9 more subclasses, one per channel
```

```typescript after
class Notification {
  constructor(private readonly channel: Channel) {}
  send(message: string) { return this.channel.deliver(message); }
}
```

### `refused-bequest`

```typescript before
class Bird {
  fly(): void { this.altitude += CLIMB_RATE; }
}

class Penguin extends Bird {
  fly(): void { throw new Error("Penguins can't fly"); }
}
```

```typescript after
class Bird {}

class FlyingBird extends Bird {
  fly(): void { this.altitude += CLIMB_RATE; }
}

class Penguin extends Bird {}
```

### `parallel-inheritance`

```typescript before
class CircleShape extends Shape {}
class SquareShape extends Shape {}
class TriangleShape extends Shape {}
class CircleRenderer extends Renderer {}
class SquareRenderer extends Renderer {}
class TriangleRenderer extends Renderer {}
```

```typescript after
class CircleShape extends Shape { render(canvas: Canvas) { /* … */ } }
class SquareShape extends Shape { render(canvas: Canvas) { /* … */ } }
class TriangleShape extends Shape { render(canvas: Canvas) { /* … */ } }
```

### `main-sequence-distance`

```typescript before
// File: src/core/ (12 concrete classes, imported everywhere, no interfaces)
export class PostgresStore { /* … */ }
```

```typescript after
// File: src/core/store.ts
export interface Store { save(order: Order): Promise<void> }
// File: src/infra/postgres-store.ts
export class PostgresStore implements Store { /* … */ }
```

### `data-clump`

```typescript before
function ship(street: string, city: string, zip: string): void { /* … */ }
function bill(street: string, city: string, zip: string): void { /* … */ }
function validate(street: string, city: string, zip: string): boolean { /* … */ }
```

```typescript after
interface Address { street: string; city: string; zip: string }

function ship(address: Address): void { /* … */ }
function bill(address: Address): void { /* … */ }
function validate(address: Address): boolean { /* … */ }
```

### `repeated-switch`

```typescript before
// File: src/badge.ts
switch (order.status) { case "paid": /* … */ case "shipped": /* … */ }
// File: src/email.ts
switch (order.status) { case "paid": /* … */ case "shipped": /* … */ }
// File: src/report.ts
switch (order.status) { case "paid": /* … */ case "shipped": /* … */ }
```

```typescript after
// File: src/order-status.ts
export const STATUS_INFO = {
  paid: { badge: "green", email: "receipt", label: "Paid" },
  shipped: { badge: "blue", email: "tracking", label: "Shipped" },
} satisfies Record<Status, StatusInfo>;
```

### `single-implementation-interface`

```swift before
protocol PriceCalculating {
    func price(for item: Item) -> Decimal
}

struct PriceCalculator: PriceCalculating {
    func price(for item: Item) -> Decimal { item.base * item.quantity }
}
```

```swift after
struct PriceCalculator {
    func price(for item: Item) -> Decimal { item.base * item.quantity }
}
```

### `liskov-substitution`

```typescript before
interface Storage {
  read(key: string): string;
  write(key: string, value: string): void;
}

class ReadOnlyStorage implements Storage {
  read(key: string) { return this.data[key]; }
  write(key: string, value: string) { throw new Error("Not supported"); }
}
```

```typescript after
interface ReadableStorage {
  read(key: string): string;
}

class ReadOnlyStorage implements ReadableStorage {
  read(key: string) { return this.data[key]; }
}
```

### `interface-segregation`

```typescript before
class ReceiptPrinter implements Device {
  print(doc: Doc) { /* … */ }
  scan() { throw new Error("Not supported"); }
  fax() { throw new Error("Not supported"); }
  staple() { throw new Error("Not supported"); }
  copy() { throw new Error("Not supported"); }
}
```

```typescript after
interface Printer {
  print(doc: Doc): void;
}

class ReceiptPrinter implements Printer {
  print(doc: Doc) { /* … */ }
}
```

### `single-override-subclass`

```typescript before
class JsonExporter extends Exporter {
  format(rows: Row[]): string { return JSON.stringify(rows); }
}

const exporter = new JsonExporter();
```

```typescript after
const exporter = new Exporter((rows: Row[]) => JSON.stringify(rows));
```

### `inappropriate-intimacy`

```typescript before
// File: src/order.ts
class Order { total() { return this.customer._discountRate * this._subtotal; } }
// File: src/customer.ts
class Customer { lastOrderTotal() { return this.lastOrder._subtotal + this.lastOrder._shipping; } }
```

```typescript after
// File: src/order.ts
class Order { total() { return this.customer.discounted(this.subtotal()); } }
// File: src/customer.ts
class Customer { lastOrderTotal() { return this.lastOrder.total(); } }
```

### `dependency-inversion`

```typescript before
class OrderService {
  private readonly repository = new PostgresOrderRepository();
}
```

```typescript after
class OrderService {
  constructor(private readonly repository: OrderRepository) {}
}
```

### `alternative-interfaces`

```typescript before
class CsvExporter {
  write(rows: Row[], path: string): void { /* … */ }
}

class JsonDumper {
  save(rows: Row[], path: string): void { /* … */ }
}
```

```typescript after
interface Exporter {
  export(rows: Row[], path: string): void;
}

class CsvExporter implements Exporter { export(rows: Row[], path: string): void { /* … */ } }
class JsonExporter implements Exporter { export(rows: Row[], path: string): void { /* … */ } }
```

### `unused-dependency`

```json before
{
  "dependencies": {
    "express": "^4.21.2",
    "left-pad": "^1.3.0"
  }
}
```

```json after
{
  "dependencies": {
    "express": "^4.21.2"
  }
}
```

### `inconsistent-terminology`

```typescript before
export function fetchUser(id: string) { /* … */ }
export function getOrder(id: string) { /* … */ }
export function loadInvoice(id: string) { /* … */ }
```

```typescript after
export function fetchUser(id: string) { /* … */ }
export function fetchOrder(id: string) { /* … */ }
export function fetchInvoice(id: string) { /* … */ }
```

### `missing-readme`

```text before
Sources/Billing/Invoice.swift
Sources/Billing/Ledger.swift
```

```text after
Sources/Billing/README.md
Sources/Billing/Invoice.swift
Sources/Billing/Ledger.swift
```

### `missing-lockfile`

```text before
package.json
src/index.ts
```

```text after
package.json
package-lock.json
src/index.ts
```

## Change rules

### `oversized-change`

```text before
$ git diff --cached --stat
 38 files changed, 1250 insertions(+), 410 deletions(-)
```

```text after
$ git diff --cached --stat
 6 files changed, 180 insertions(+), 42 deletions(-)
```

### `complexity-ratchet`

```typescript before
// cyclomatic complexity 14 on main, 16 in this change
function route(request: Request): Response {
  if (request.path === "/health") return ok();
  if (request.path === "/metrics") return metrics(); // new branch
  // … 14 more branches
}
```

```typescript after
// cyclomatic complexity 3 in this change
const ROUTES: Record<string, Handler> = { "/health": ok, "/metrics": metrics /* … */ };

function route(request: Request): Response {
  return (ROUTES[request.path] ?? notFound)(request);
}
```

### `public-api-growth`

```swift before
// File: Sources/Billing/Ledger.swift
public func rebuildIndexes(in ledger: Ledger) {
    ledger.reindex()
}
```

```swift after
// File: Sources/Billing/Ledger.swift
func rebuildIndexes(in ledger: Ledger) {
    ledger.reindex()
}
```

## Commit messages

### `commit-subject-format`

```text before
Fix crash when the config file is empty
```

```text after
config: fix crash when the file is empty
```

### `commit-subject-length`

```text before
config: fix the crash that happens when the config file exists but is completely empty
```

```text after
config: fix crash when the file is empty

The loader read the first byte without checking the length, so an
existing but empty file crashed instead of loading the defaults.
```

### `commit-subject-period`

```text before
config: fix crash when the file is empty.
```

```text after
config: fix crash when the file is empty
```

### `commit-imperative-mood`

```text before
config: fixed crash when the file is empty
```

```text after
config: fix crash when the file is empty
```

### `commit-blank-line`

```text before
config: fix crash when the file is empty
The loader now checks the length before reading.
```

```text after
config: fix crash when the file is empty

The loader now checks the length before reading.
```

### `commit-body-wrap`

```text before
config: fix crash when the file is empty

The loader read the first byte without checking the length, so an existing but empty file crashed.
```

```text after
config: fix crash when the file is empty

The loader read the first byte without checking the length, so an
existing but empty file crashed.
```

### `commit-trailers`

```text before
config: fix crash when the file is empty

Reported-by:Alex Example
Signed-off-by: Sam Example <sam@example.com>
```

```text after
config: fix crash when the file is empty

Reported-by: Alex Example
```

### `commit-email`

```text before
config: fix crash when the file is empty

Reported-by: Alex Example <alex@example.com>
```

```text after
config: fix crash when the file is empty

Reported-by: Alex Example
```
