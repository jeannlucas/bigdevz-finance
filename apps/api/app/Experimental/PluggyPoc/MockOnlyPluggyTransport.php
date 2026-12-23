<?php

namespace App\Experimental\PluggyPoc;

use Closure;
use GuzzleHttp\Psr7\Response as Psr7Response;
use Illuminate\Http\Client\Response;
use RuntimeException;

/**
 * Transporte exclusivamente em memória para a POC Meu Pluggy BYOC.
 * Não delega para clientes HTTP, não possui fallback de rede e rejeita requisições sem fixture.
 */
final class MockOnlyPluggyTransport implements ExperimentalPluggyTransportInterface
{
    /** @var array<int, array{method: string, url: string, data: array<string, mixed>, headers: array<string, string>}> */
    private array $recordedRequests = [];

    /** @var array<string, Response|Closure> */
    private array $fixtures = [];

    private ?Closure $handler = null;

    /**
     * @param  array<string, Response|Closure>  $fixtures
     */
    public function __construct(array $fixtures = [], ?callable $handler = null)
    {
        $this->fixtures = $fixtures;
        $this->handler = $handler ? Closure::fromCallable($handler) : null;
    }

    public static function fromHandler(callable $handler): self
    {
        return new self([], $handler);
    }

    public function registerFixture(string $method, string $url, Response|callable $response): self
    {
        $key = strtoupper($method).' '.$url;
        $this->fixtures[$key] = $response instanceof Response ? $response : Closure::fromCallable($response);

        return $this;
    }

    public function send(string $method, string $url, array $data = [], array $headers = []): Response
    {
        if (! $this->isAuthorizedEnvironment()) {
            throw new RuntimeException('ExperimentalPluggyClient is strictly blocked outside authorized test environment.');
        }

        $normalizedMethod = strtoupper($method);
        $this->recordedRequests[] = [
            'method' => $normalizedMethod,
            'url' => $url,
            'data' => $data,
            'headers' => $headers,
        ];

        $key = $normalizedMethod.' '.$url;
        if (array_key_exists($key, $this->fixtures)) {
            $fixture = $this->fixtures[$key];

            return $fixture instanceof Closure
                ? $this->assertValidResponse($fixture($normalizedMethod, $url, $data, $headers))
                : $fixture;
        }

        if ($this->handler !== null) {
            $result = ($this->handler)($normalizedMethod, $url, $data, $headers);
            if ($result !== null) {
                return $this->assertValidResponse($result);
            }
        }

        throw new RuntimeException("No synthetic fixture registered for [{$normalizedMethod} {$url}].");
    }

    /**
     * @return array<int, array{method: string, url: string, data: array<string, mixed>, headers: array<string, string>}>
     */
    public function recordedRequests(): array
    {
        return $this->recordedRequests;
    }

    public static function jsonResponse(array|string $body, int $status = 200, array $headers = []): Response
    {
        $encoded = is_string($body) ? $body : json_encode($body, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE | JSON_THROW_ON_ERROR);
        $mergedHeaders = array_merge(['Content-Type' => 'application/json'], $headers);

        return new Response(new Psr7Response($status, $mergedHeaders, $encoded));
    }

    private function isAuthorizedEnvironment(): bool
    {
        return app()->runningUnitTests() || app()->environment('testing') || defined('PHPUNIT_COMPOSER_INSTALL');
    }

    private function assertValidResponse(mixed $response): Response
    {
        if (! $response instanceof Response) {
            throw new RuntimeException('Simulated fixture handler must return an Illuminate\\Http\\Client\\Response.');
        }

        return $response;
    }
}
