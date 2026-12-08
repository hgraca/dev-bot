---
date: 2026-09-15
keywords: ["laravel", "routing", "controller", "route-defaults"]
trigger-on: ["laravel-route-defaults", "laravel-controller-params"]
---

## Laravel route defaults DO reach the controller method, but only positionally

`Route::get('/x', Controller::class)->defaults('flag', true)` really does populate `__invoke(Request $request, bool $flag = false)` — it is not limited to URL generation, despite `Route::defaults()` being documented that way. `Illuminate\Routing\RouteParameterBinder::replaceDefaults()` merges the route's `defaults` array into the bound parameters (any default key not already present is added as a parameter), and `ControllerDispatcher` then invokes the method with `array_values($parameters)`. Two properties make it a trap rather than a feature: the scalar argument is filled by _position_, not by name, so it holds only while the route has no other parameters and the signature order happens to line up with the parameter array; and the behaviour is invisible from the controller, because reading the method tells you nothing about which routes opt in — you have to go read the route table. When a controller needs to behave differently per route, a second named action reached by `[Controller::class, 'searchIndexed']` is explicit, statically visible, and already a common shape in Laravel codebases.
