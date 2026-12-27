<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

/**
 * Quais avisos a pessoa quer receber no aparelho. Sem registro, todos.
 * `connection` é reservado pelo Eloquent, por isso a coluna `bank_connection`.
 */
class PushPreference extends Model
{
    protected $primaryKey = 'user_id';

    public $incrementing = false;

    protected $fillable = ['user_id', 'due', 'bank', 'bank_connection'];

    protected $attributes = ['due' => true, 'bank' => true, 'bank_connection' => true];

    protected function casts(): array
    {
        return ['due' => 'boolean', 'bank' => 'boolean', 'bank_connection' => 'boolean'];
    }

    public static function of(User $user): self
    {
        return self::query()->firstOrNew(['user_id' => $user->id]);
    }

    /** @return array{due: bool, bank: bool, connection: bool} */
    public function toChoices(): array
    {
        return ['due' => $this->due, 'bank' => $this->bank, 'connection' => $this->bank_connection];
    }
}
