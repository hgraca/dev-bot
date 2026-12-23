<?php

declare(strict_types=1);

namespace PokeParser\Application;

use PokeParser\Bus\QueryDispatcher;
use PokeParser\Domain\GrowthRateLevelTable;
use PokeParser\Domain\Pokemon;
use PokeParser\Domain\PokemonName;

final readonly class PokemonLevelService
{
    public function __construct(private QueryDispatcher $queryDispatcher) {}

    /**
     * @param PokemonName ...$names
     * @return Pokemon[]
     */
    public function calculateLevels(PokemonName ...$names): array
    {
        $results = [];

        foreach ($names as $name) {
            /** @var PokemonDataResult $dataResult */
            $dataResult = $this->queryDispatcher->dispatch(new FetchPokemonData($name));
            /** @var GrowthRateLevelTable $levelTable */
            $levelTable = $this->queryDispatcher->dispatch(
                new FetchGrowthRateLevels($dataResult->growthRateReference),
            );
            $level = $levelTable->levelFor($dataResult->experience) ?? throw new \RuntimeException('No level found for experience');

            $results[] = new Pokemon(
                $dataResult->name,
                new \PokeParser\Domain\ExperiencePoints($dataResult->experience),
                $dataResult->species,
                $level,
            );
        }

        return $results;
    }
}