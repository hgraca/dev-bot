<?php

declare(strict_types=1);

namespace PokeParser\Application;

use PokeParser\Domain\GrowthRateReference;
use PokeParser\Domain\PokemonName;
use PokeParser\Domain\Species;

final class PokemonDataResult
{
    public readonly PokemonName $name;
    public readonly int $experience;
    public readonly Species $species;
    public readonly GrowthRateReference $growthRateReference;

    public function __construct(
        PokemonName $name,
        int $experience,
        Species $species,
        GrowthRateReference $growthRateReference,
    ) {
        $this->name = $name;
        $this->experience = $experience;
        $this->species = $species;
        $this->growthRateReference = $growthRateReference;
    }
}
