<?php

declare(strict_types=1);

namespace PokeParser\Bus;

final readonly class QueryDispatcher
{
    public function __construct(private HandlerResolver $handlerResolver) {}

    /**
     * @template TResult
     * @param Query<TResult> $query
     * @return TResult
     */
    public function dispatch(Query $query): mixed
    {
        $handler = $this->handlerResolver->resolve($query::class . 'Handler');

        if (!is_callable($handler)) {
            throw new \RuntimeException($handler::class . ' is not invokable');
        }

        return $handler($query);
    }
}
