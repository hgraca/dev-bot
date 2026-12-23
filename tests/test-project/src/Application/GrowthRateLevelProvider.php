<?php

declare(strict_types=1);

namespace PokeParser\Application;

use PokeParser\Domain\GrowthRateReference;
use PokeParser\Domain\GrowthRateLevelTable;

interface GrowthRateLevelProvider
{
    public function fetchGrowthRateLevels(GrowthRateReference $reference): GrowthRateLevelTable;
}