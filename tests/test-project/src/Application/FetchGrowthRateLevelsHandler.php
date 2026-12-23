<?php

declare(strict_types=1);

namespace PokeParser\Application;

use PokeParser\Bus\QueryHandler;

/** @implements QueryHandler<FetchGrowthRateLevels> */
final readonly class FetchGrowthRateLevelsHandler implements QueryHandler
{
    public function __construct(private GrowthRateLevelProvider $provider) {}

    public function __invoke(FetchGrowthRateLevels $query): \PokeParser\Domain\GrowthRateLevelTable
    {
        return $this->provider->fetchGrowthRateLevels($query->reference);
    }
}