<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->boolean('is_owner')->default(false);
            // Preenchido: a senha é provisória e precisa ser trocada no primeiro acesso.
            $table->timestampTz('temporary_password_expires_at')->nullable();
            $table->timestampTz('last_login_at')->nullable();
            $table->timestampTz('last_seen_at')->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->dropColumn(['is_owner', 'temporary_password_expires_at', 'last_login_at', 'last_seen_at']);
        });
    }
};
