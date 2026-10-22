package torrentbridge

import (
	"github.com/anacrolix/torrent/bencode"
	"github.com/anacrolix/torrent/metainfo"
)

func encodeInfo(info metainfo.Info) ([]byte, error) { return bencode.Marshal(info) }
