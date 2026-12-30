# frozen_string_literal: true

require "openssl"

module LedgerLog
  # The hash tree of RFC 9162, section 2.1. Whoever holds the root of the
  # first n entries can be shown, with about log2(n) hashes, that one entry is
  # among them (inclusion) and that a later tree still begins with the same n
  # (consistency).
  #
  # Every eighth level is stored (HashStore): the hash of each full stretch of
  # 1, 256, 65,536, ... entries. The rest is worked out from those.
  class Merkle
    HEIGHT = 8
    WIDTH = 1 << HEIGHT

    def self.leaf(data) = OpenSSL::Digest::SHA256.digest("\x00".b + data)
    def self.parent(left, right) = OpenSSL::Digest::SHA256.digest("\x01".b + left + right)

    # stored: an object whose get(level, index) gives the hash of the full
    # subtree of 256**level entries.
    def initialize(stored)
      @stored = stored
      @nodes = {}
    end

    def root(size)
      raise ArgumentError, "an empty log has no root here" unless size.positive?

      range(0, size)
    end

    # The hashes beside the path from an entry up to the root, lowest first.
    def inclusion(index, size)
      raise ArgumentError, "entry #{index} is not among the first #{size}" unless index.between?(0, size - 1)

      walk(index, 0, size)
    end

    # The hashes that show the tree of size begins with the tree of earlier.
    def consistency(earlier, size)
      raise ArgumentError, "#{earlier} is not between 1 and #{size}" unless earlier.between?(1, size)

      earlier == size ? [] : grow(earlier, 0, size, whole: true)
    end

    # The hash of the full subtree of 2**height entries that is index'th of its height.
    def node(height, index)
      return @stored.get(height / HEIGHT, index) if (height % HEIGHT).zero?

      @nodes[[height, index]] ||= join(height, index)
    end

    # The same from its two halves, for a level that is not stored yet.
    def join(height, index) = Merkle.parent(node(height - 1, 2 * index), node(height - 1, (2 * index) + 1))

    private

    def range(first, count)
      height = count.bit_length - 1
      return node(height, first >> height) if count == 1 << height

      left = split(count)
      Merkle.parent(range(first, left), range(first + left, count - left))
    end

    # The largest power of two smaller than count.
    def split(count) = 1 << ((count - 1).bit_length - 1)

    def walk(index, first, count)
      return [] if count == 1

      left = split(count)
      return walk(index, first, left) << range(first + left, count - left) if index < left

      walk(index - left, first + left, count - left) << range(first, left)
    end

    def grow(earlier, first, count, whole:)
      return whole ? [] : [range(first, count)] if earlier == count

      left = split(count)
      return grow(earlier, first, left, whole:) << range(first + left, count - left) if earlier <= left

      grow(earlier - left, first + left, count - left, whole: false) << range(first, left)
    end
  end
end
