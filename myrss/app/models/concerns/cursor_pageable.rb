module CursorPageable
  extend ActiveSupport::Concern

  included do
    # Subclasses can override this to change the cursor timestamp column.
    # Default: published_at (for Article), override to created_at for others.
    class_attribute :cursor_timestamp_column, default: :published_at
  end

  class_methods do
    # Cursor-based pagination using (timestamp_column, id) composite key in descending order.
    # @param cursor [String, nil] "timestamp_iso8601:id" format cursor
    # @param limit [Integer] number of records per page (default: 20)
    # @return [ActiveRecord::Relation]
    def cursor_paginate(cursor:, limit: 20)
      tbl = connection.quote_table_name(table_name)
      ts_col = cursor_timestamp_column
      qualified_ts = "#{tbl}.#{connection.quote_column_name(ts_col)}"
      qualified_id = "#{tbl}.#{connection.quote_column_name(:id)}"

      scope = order(Arel.sql("#{qualified_ts} DESC, #{qualified_id} DESC"))

      if cursor.present?
        decoded = decode_cursor(cursor)
        if decoded
          cursor_ts, cursor_id = decoded
          scope = scope.where(
            "(#{qualified_ts}, #{qualified_id}) < (?, ?)", cursor_ts, cursor_id
          )
        end
      end

      scope.limit(limit)
    end

    # Encode a record into a cursor string
    def encode_cursor(record)
      ts = record.public_send(cursor_timestamp_column)
      "#{ts.iso8601(6)}:#{record.id}"
    end

    private

    def decode_cursor(cursor)
      # Cursor format: "2026-04-01T23:42:17.562715Z:42"
      # The ISO8601 timestamp contains colons, so we split on the last colon
      last_colon = cursor.rindex(":")
      return nil unless last_colon&.positive?

      timestamp_str = cursor[0...last_colon]
      id_str = cursor[(last_colon + 1)..]

      parsed_time = Time.zone.parse(timestamp_str)
      parsed_id = Integer(id_str, 10)
      return nil unless parsed_time && parsed_id.positive?

      [parsed_time, parsed_id]
    rescue ArgumentError, TypeError
      nil
    end
  end
end
