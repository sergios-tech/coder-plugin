# Angular

Applies to: a project whose `package.json` lists `@angular/core`, not the older package `angular`.

Official documentation: `https://angular.dev`

A number in brackets says from which version a statement holds. "(22)" alone means that it is documented for 22, and
that earlier versions were not checked. They were confirmed in December 2026 in the documentation of 22.3 and in the
type declarations of 22.2 and 20.3.

## Before you start

For the one who plans the audit. Find these out once and pass them on:

- **Version:** from `node_modules/@angular/core/package.json`, else from the lock file, else the lowest version that
  the range in `package.json` allows. Say which of them it was.
- **Newer than 22:** what this file says about defaults, removals and stability is then open. The installed type
  declarations decide, `node_modules/@angular/*/**/*.d.ts`, where tags such as `@publicApi`, `@experimental` and
  `@deprecated` name the version.
- **Change detection:** with zone.js or without? Without it is the default (21), unless
  `provideZoneChangeDetection` is called. In 20 it takes `provideZonelessChangeDetection()` (stable from 20.2).
- **`OnPush`:** the default (22). Before that, a component without `changeDetection` is checked every time.
- **Server rendering:** is `@angular/ssr` in use?
- **Tests:** Vitest or Karma, and is zone.js loaded for them?

An older way to write something is no finding. `@Input()` is still fully supported (22). `@HostListener` and
`@HostBinding` exist only for older code (22), but they work. Report them only if a rule of the project forbids them.

## correctness

- **Two requests that overtake each other.** A handler that calls `subscribe` each time it runs, for a search field,
  a route parameter or in an effect, lets a slow earlier answer replace a later one. For reading, `switchMap` drops
  the earlier one. `httpResource`, `resource` and `rxResource` cancel or drop it when their parameters change; they
  are stable from 22 and experimental before. A `loader` must pass on its `abortSignal` to stop the request itself
  (22).
- **The same cure on a write is a mistake.** Unsubscribing aborts a running request (22), so `switchMap` on a save
  can lose the first save. Resources are for reading only (20).
- **`@for` with `track $index`** ties the row on the page to its position. When rows are added in front, removed or
  sorted, what a row holds by itself, such as text in a field, focus or the state of a component, ends up with
  another item. Track an id. `$index` is fine for a list that never changes, and tracking the object itself is
  allowed but slow when objects are made anew (22).
- **`HttpClient` is lazy:** without a subscription nothing is sent, and two subscriptions send two requests (22). Look
  for a `post()` whose result nobody uses, and for two `async` pipes on one source.
- **The type in `get<T>()` is not checked** at run time (22). That matters where the server can send something else.
- **`toSignal`** is `undefined` until the first value, unless `initialValue` or `requireSync` is set. Each call
  subscribes again (22).
- **Routes:** the first match wins, so the more specific one comes first (22). A guard redirects by returning a
  `UrlTree` or `RedirectCommand`, not by returning `false` and navigating itself (22).
- **Signal Forms** (stable from 22): `submit()` marks the fields as touched, does not call the action while the form
  is invalid, and refuses a second call while the first one runs. A form that is sent another way has none of that.
  While an asynchronous check runs, `valid()` is false but `invalid()` need not be true.

## state

- **An object changed inside a signal.** A signal compares by `Object.is` (22). After `list().push(x)`,
  `list().sort()`, `item().name = 'x'`, or `update` that returns the same object, nobody is told: a `computed` keeps
  its old value and the page stays as it was. An event handler in the same component can hide this, because that
  component is then checked anyway. `asReadonly()` does not protect the content.
- **An input object that was changed** by the parent: an `OnPush` child is not checked, since the reference is the
  same (22).
- **A plain field that is set later,** in a timer, a promise or a subscription, does not reach the page without
  zone.js. What does (22): a signal that the template reads, `markForCheck`, which the `async` pipe calls,
  `ComponentRef.setInput`, and an event handler of a template.
- **An effect that copies state to state** can run in a circle or cause `ExpressionChangedAfterItHasBeenChecked`
  (22). `computed` derives a value; `linkedSignal` (stable from 20) also lets it be changed. Writing a signal in an
  effect is allowed as such: `allowSignalWrites` is no longer needed (20).
- **Reads after an `await`** are not tracked, nor those in a branch that did not run (22).
- **Where it is called:** `effect`, `toSignal`, and `takeUntilDestroyed` without an argument need a constructor or a
  field initialiser. Elsewhere they need an `Injector` or a `DestroyRef` (22).
- **`NgZone.onStable`** and `onMicrotaskEmpty` never fire without zone.js, and `isStable` is always true (22).

## performance

- **What nobody stops:** `setInterval`, `addEventListener`, observers of the browser, and `subscribe` on a source that
  does not end. They need `DestroyRef.onDestroy`, `ngOnDestroy` or `takeUntilDestroyed` (stable from 19). It adds up in
  a component that comes and goes; in a service of the root it runs once. No leak: `effect`, `toSignal` and the
  `async` pipe, which clean up themselves (22), and a single request, which usually ends by itself. Its callback can
  still run after the component is gone (22).
- **A method called in a template** runs at each check of that component. It matters for work on long lists; `computed`
  keeps the result.
- **`@defer`** does not split off a component that the same file also uses outside the block or in a query. It makes
  the page jump if it holds what is visible at the start (22).
- **Routes** with `component` are in the first download; `loadComponent` and `loadChildren` are not (22). Name the
  part that few visitors need.
- **Server rendering:** answers to `GET` and `HEAD` are handed to the browser, but not those with credentials or an
  `Authorization` header, which are fetched twice (22).

## security

- **`bypassSecurityTrust...`** switches off the protection. Follow the value back to where it is made: a constant of
  the build is fine, anything that a user or another system can write is an attack on every reader. It also counts when
  the server was meant to clean it but does not say so.
- **`[innerHTML]` alone** is sanitized (22), so it is no hole by itself. Not protected: `nativeElement.innerHTML`,
  `document` and libraries that write to the page (22), and a template that is put together from data at run time.
- **Guards** keep honest people on their way, and never replace a check on the server (22). Compare all routes: one
  without the guard that its neighbours or the documents demand is a finding. `canActivateChild` on a parent runs for
  all its children (22).
- **The XSRF header** of `HttpClient` goes only to relative addresses and the page's own origin, and only with requests
  that change something (22). For another origin, or a cookie of another name, look for what replaces it.
- **Server rendering:** a variable of a module, and a provider with `useValue`, live on for the next visitor. What
  belongs to one request needs a factory (22). `includeRequestsWithAuthHeaders` and `includeRequestsWithCredentials`
  put personal answers into the page (22), which matters if pages are cached. `allowedHosts` with `*` accepts any host
  name, and `trustProxyHeaders` is right only behind a proxy that sets them (22).

## structure

- The documentation puts requests into services (22). A component that makes its own is a finding only if the same
  request or rule exists twice, or if the project's documents forbid it.
- Signals for the value, the loading and the error, set by hand in several components, are one rule written several
  times. Look whether one of them forgets a case.

## errors

- **`catchError(() => of(...))` in front of `subscribe`** makes a failure look like a success: what follows runs, with
  the message, the navigation and the clearing of the form. The same goes for `EMPTY` where somebody waits for a value.
- **`subscribe` without `error`,** and a resource whose `error()` no template shows: the user sees nothing, or waits.
- **`value()` of a resource throws** while the resource is in its error state (20). `hasValue()` comes first. A signal
  from `toSignal` throws the error of its source when it is read (22).
- A failed connection and a time limit have the status `0` (22), so a handler for status codes needs a case for it.

## tests

- `await fixture.whenStable()` waits as the application does. `detectChanges()` is possible but better avoided without
  zone.js (22).
- Without `HttpTestingController.verify()`, a request that nobody expected goes unnoticed (22).
- `fakeAsync` and `tick` need zone.js, and with Vitest also its patch in the polyfills (22).
- An `expect` in a `subscribe` callback that never runs passes.

## accessibility

- ARIA attributes are bound as `[attr.aria-label]` or `[aria-label]` (22).
- After a navigation, focus falls back to the page as a whole unless somebody moves it, for example on `NavigationEnd`
  (22).
- `routerLinkActive` marks the current page only by a class. `ariaCurrentWhenActive` also says it (22).
- What `@defer` loads later is not announced by itself; it takes an `aria-live` region around the block (22).
