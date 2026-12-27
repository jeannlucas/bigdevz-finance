<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /** Conta criada pela conexão: a primeira importação define o saldo inicial. */
    public function up(): void
    {
        Schema::table('pluggy_account_links', function (Blueprint $table): void {
            $table->boolean('set_opening_balance')->default(false);
        });
    }

    public function down(): void
    {
        Schema::table('pluggy_account_links', function (Blueprint $table): void {
            $table->dropColumn('set_opening_balance');
        });
    }
};
