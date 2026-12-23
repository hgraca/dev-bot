<?php

declare(strict_types=1);

namespace PokeParser\Bus;

interface HandlerResolver
{
    public function resolve(string $handlerFqcn): object;
}
