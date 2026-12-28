<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Par de chaves do servidor, criado no primeiro uso. A privada fica cifrada.
        Schema::create('push_keys', function (Blueprint $table): void {
            $table->unsignedSmallInteger('id')->primary();
            $table->string('public_key', 120);
            $table->text('private_key');
            $table->timestamps();
        });

        Schema::create('push_subscriptions', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->text('endpoint');
            $table->char('endpoint_hash', 64)->unique();
            $table->string('p256dh', 120);
            $table->string('auth', 60);
            $table->timestamps();
        });

        Schema::create('push_preferences', function (Blueprint $table): void {
            $table->foreignId('user_id')->primary()->constrained()->cascadeOnDelete();
            $table->boolean('due')->default(true);
            $table->boolean('bank')->default(true);
            $table->boolean('bank_connection')->default(true);
            $table->timestamps();
        });

        // Um registro por aviso enviado, para nunca repetir o mesmo.
        Schema::create('push_deliveries', function (Blueprint $table): void {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->string('kind', 20);
            $table->string('delivery_key', 120);
            $table->timestamp('sent_at');
            $table->unique(['user_id', 'delivery_key']);
            $table->index(['user_id', 'kind', 'sent_at']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('push_deliveries');
        Schema::dropIfExists('push_preferences');
        Schema::dropIfExists('push_subscriptions');
        Schema::dropIfExists('push_keys');
    }
};
