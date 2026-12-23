<?php

declare(strict_types=1);

namespace PokeParser\Application;

use PokeParser\Domain\PokemonName;

interface PokemonDataProvider
{
    public function fetchPokemonData(PokemonName $name): PokemonDataResult;
}