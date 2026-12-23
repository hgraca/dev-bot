<?php

declare(strict_types=1);

namespace PokeParser\Application;

use PokeParser\Bus\Query;
use PokeParser\Domain\GrowthRateLevelTable;
use PokeParser\Domain\GrowthRateReference;

/** @implements Query<GrowthRateLevelTable> */
final readonly class FetchGrowthRateLevels implements Query
{
    public function __construct(public readonly GrowthRateReference $reference) {}
}