<?php

namespace App\Observers;

use App\Services\AuditLogger;
use BackedEnum;
use DateTimeInterface;
use Illuminate\Database\Eloquent\Model;

abstract class BaseAuditObserver
{
    /**
     * Columns that do not represent meaningful business changes on update.
     *
     * @var list<string>
     */
    protected array $ignoredUpdateColumns = [
        'created_at',
        'updated_at',
        'remember_token',
        'email_verified_at',
    ];

    public function __construct(
        protected readonly AuditLogger $logger,
    ) {}

    abstract protected function entityType(): string;

    abstract protected function entityLabel(Model $model): string;

    public function created(Model $model): void
    {
        $this->logger->record(
            action: 'created',
            entityType: $this->entityType(),
            entityId: $model->getKey(),
            entityLabel: $this->entityLabel($model),
            changes: [
                'after' => $this->logger->sanitizeAttributes($model->getAttributes()),
            ],
        );
    }

    public function updated(Model $model): void
    {
        $changes = $model->getChanges();
        $before = [];
        $after = [];
        $geomUpdated = false;
        $passwordUpdated = false;

        foreach ($changes as $key => $newValue) {
            if (in_array($key, $this->ignoredUpdateColumns, true)) {
                continue;
            }

            if ($key === 'password') {
                $passwordUpdated = true;

                continue;
            }

            if ($key === 'geom') {
                $geomUpdated = true;

                continue;
            }

            $originalValue = $model->getOriginal($key);

            if ($this->normalizeForComparison($originalValue) === $this->normalizeForComparison($newValue)) {
                continue;
            }

            $before[$key] = $originalValue;
            $after[$key] = $newValue;
        }

        if ($before === [] && $after === [] && ! $geomUpdated && ! $passwordUpdated) {
            return;
        }

        $payload = [];
        if ($before !== [] || $after !== []) {
            $payload['before'] = $this->logger->sanitizeAttributes($before);
            $payload['after'] = $this->logger->sanitizeAttributes($after);
        }
        if ($geomUpdated) {
            $payload['geom_updated'] = true;
        }
        if ($passwordUpdated) {
            $payload['password_updated'] = true;
        }

        $this->logger->record(
            action: 'updated',
            entityType: $this->entityType(),
            entityId: $model->getKey(),
            entityLabel: $this->entityLabel($model),
            changes: $payload,
        );
    }

    public function deleted(Model $model): void
    {
        $this->logger->record(
            action: 'deleted',
            entityType: $this->entityType(),
            entityId: $model->getKey(),
            entityLabel: $this->entityLabel($model),
            changes: [
                'before' => $this->logger->sanitizeAttributes($model->getAttributes()),
            ],
        );
    }

    private function normalizeForComparison(mixed $value): mixed
    {
        if ($value instanceof BackedEnum) {
            return $value->value;
        }

        if ($value instanceof DateTimeInterface) {
            return $value->format(DateTimeInterface::ATOM);
        }

        return $value;
    }
}
