package realtime

import (
	"context"
	"fmt"
	"sync"

	goredis "github.com/redis/go-redis/v9"
)

// RedisPubSubSource adapts *go-redis/v9.Client to PubSubSource.
type RedisPubSubSource struct {
	client *goredis.Client
}

// NewRedisPubSubSource creates a PubSubSource backed by go-redis.
func NewRedisPubSubSource(client *goredis.Client) *RedisPubSubSource {
	return &RedisPubSubSource{client: client}
}

// Subscribe opens a Redis Pub/Sub subscription and waits for subscription confirmation.
func (s *RedisPubSubSource) Subscribe(ctx context.Context, channel string) (Subscription, error) {
	pubsub := s.client.Subscribe(ctx, channel)
	if _, err := pubsub.Receive(ctx); err != nil {
		_ = pubsub.Close()
		return nil, fmt.Errorf("subscribe redis channel %q: %w", channel, err)
	}

	subCtx, cancel := context.WithCancel(context.Background())
	out := make(chan string, 16)
	rawCh := pubsub.Channel()

	sub := &redisSubscription{
		pubsub: pubsub,
		cancel: cancel,
		out:    out,
		done:   make(chan struct{}),
	}

	go func() {
		defer close(sub.done)
		defer close(out)
		for {
			select {
			case <-subCtx.Done():
				return
			case msg, ok := <-rawCh:
				if !ok {
					return
				}
				select {
				case out <- msg.Payload:
				default:
					// Coalesce bursts; watcher re-reads authoritative state from Redis.
				}
			}
		}
	}()

	return sub, nil
}

type redisSubscription struct {
	pubsub    *goredis.PubSub
	cancel    context.CancelFunc
	out       chan string
	done      chan struct{}
	closeOnce sync.Once
	closeErr  error
}

func (s *redisSubscription) Channel() <-chan string {
	return s.out
}

func (s *redisSubscription) Close() error {
	s.closeOnce.Do(func() {
		s.cancel()
		s.closeErr = s.pubsub.Close()
		<-s.done
	})
	return s.closeErr
}
