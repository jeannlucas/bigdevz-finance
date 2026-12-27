<?php

namespace Tests\Feature;

use App\Services\Pluggy\PluggyApiClient;
use App\Services\Pluggy\PluggyHttpTransportInterface;
use App\Services\Pluggy\SyntheticPluggyHttpTransport;
use Illuminate\Http\Client\Request;
use Illuminate\Support\Facades\Http;
use RuntimeException;
use Tests\TestCase;

class PluggyPaginationTest extends TestCase
{
    public function test_next_query_string_is_reduced_to_the_decoded_after_cursor(): void
    {
        config(['pluggy.synthetic_transport' => false, 'pluggy.base_url' => 'https://pluggy.test']);
        Http::preventStrayRequests();
        Http::fake(['pluggy.test/*' => Http::sequence()
            ->push(['results' => [['id' => 'tx-1']], 'next' => '?accountId=acc-1&after=abc%3D%3D'])
            ->push(['results' => [['id' => 'tx-2']], 'next' => null])]);

        $client = app(PluggyApiClient::class);
        $first = $client->listTransactionsPage('key', 'acc-1');
        $second = $client->listTransactionsPage('key', 'acc-1', null, $first['nextCursor']);

        $this->assertSame('abc==', $first['nextCursor']);
        $this->assertNull($second['nextCursor']);
        Http::assertSent(fn (Request $request): bool => ($request->data()['after'] ?? null) === 'abc=='
            && $request->data()['accountId'] === 'acc-1');
    }

    public function test_next_without_after_fails_instead_of_ending_the_import(): void
    {
        config(['pluggy.synthetic_transport' => false, 'pluggy.base_url' => 'https://pluggy.test']);
        Http::preventStrayRequests();
        Http::fake(['pluggy.test/*' => Http::response(['results' => [], 'next' => '?accountId=acc-1'])]);

        $this->expectException(RuntimeException::class);
        app(PluggyApiClient::class)->listTransactionsPage('key', 'acc-1');
    }

    public function test_synthetic_transport_follows_the_contract_and_returns_every_transaction(): void
    {
        config(['pluggy.synthetic_transport' => true]);
        $this->assertInstanceOf(SyntheticPluggyHttpTransport::class, app(PluggyHttpTransportInterface::class));

        $client = app(PluggyApiClient::class);
        $key = $client->authenticate('synthetic-client', 'synthetic-secret');
        $this->assertSame('item-1', $client->getItem($key, 'item-1')['id']);
        $this->assertCount(2, $client->listAccounts($key, 'item-1'));

        foreach (['syn-mp-checking' => 460, 'syn-mp-credit' => 168] as $accountId => $expected) {
            $ids = [];
            $cursor = null;
            for ($page = 0; $page < 10; $page++) {
                $response = $client->listTransactionsPage($key, $accountId, null, $cursor);
                array_push($ids, ...array_column($response['results'], 'id'));
                $cursor = $response['nextCursor'];
                if ($cursor === null) {
                    break;
                }
            }

            $this->assertNull($cursor);
            $this->assertCount($expected, array_unique($ids));
        }
    }
}
