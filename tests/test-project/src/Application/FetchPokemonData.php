<?php

declare(strict_types=1);

namespace PokeParser\Application;

use PokeParser\Bus\Query;
use PokeParser\Domain\PokemonName;

/** @implements Query<PokemonDataResult> */
final readonly class FetchPokemonData implements Query
{
    public function __construct(public readonly PokemonName $pokemonName) {}
}