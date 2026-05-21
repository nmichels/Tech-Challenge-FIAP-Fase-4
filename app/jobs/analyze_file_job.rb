class AnalyzeFileJob < ApplicationJob
  queue_as :default

  def perform(analysis_id)
    analysis = Analysis.find(analysis_id)

    analysis.update!(status: "processing")

    result = if analysis.kind == "audio"
      analyze_audio(analysis)
    elsif analysis.kind == "image"
      analyze_image(analysis)
    else
      "Unsupported file type"
    end

    analysis.update!(
      status: "completed",
      result: result
    )
  rescue => e
    analysis.update!(
      status: "failed",
      result: e.message
    ) if analysis

    raise e
  end

  private

  def client
    @client ||= OpenAI::Client.new(
      api_key: ENV.fetch("OPENAI_API_KEY")
    )
  end

  def analyze_audio(analysis)
    file_path = download_file(analysis)
    base_64_audio = Base64.strict_encode64(File.binread(file_path))

    prompt = <<~PROMPT
      You are analyzing women's health related audio.

      Evaluate the attached audio and:
      1. Try to detect possible issues with the lung recorded audio
      2. Point out the characteristics that lead you to believe that a given lung disease is present.
    PROMPT

    response = client.chat.completions.create(
        model: "gpt-audio-1.5",
        messages: [
          {
            role: "system",
            content: "You are a healthcare support assistant specialized in women's health triage. #{prompt}"
          },
          {
            role: "user",
            content: [
              type: "input_audio",
              input_audio: {
                data: base_64_audio,
                format: "wav"
              }
            ]
          }
        ],
        modalities: ["text"],
        temperature: 0.2,
    )

    response.choices.first.message.content
  ensure
    File.delete(file_path) if file_path && File.exist?(file_path)
  end

  def analyze_image(analysis)
    file_path = download_file(analysis)

    base64_image = Base64.strict_encode64(File.read(file_path))

    response = client.chat.completions.create(
        model: "gpt-5.4",
        messages: [
          {
            role: "system",
            content: "You are a clinical assistant, specialized in women breast cancer."
          },
          {
            role: "user",
            content: [
              {
                type: "text",
                text: <<~TEXT
                  Analyze this women's health related image. You should expect as input a high-resolution histopathological image of breast tissue.

                  Tasks:
                  - Identify possible visible clinical anomalies.
                  - Mention suspicious patterns conservatively.
                  - Mention if there are possible indications compatible with breast cancer or other abnormalities.
                  - Clearly state uncertainty.
                  - Recommend medical review.
                  - Provide your feedback as why it looks malignant or benign, based on identified evidences.
                TEXT
              },
              {
                type: "image_url",
                image_url: {
                  url: "data:image/png;base64,#{base64_image}"
                }
              }
            ]
          }
        ],
        temperature: 0.1
    )

    response.choices.first.message.content
  ensure
    File.delete(file_path) if file_path && File.exist?(file_path)
  end

  private

  def download_file(analysis)
    extension = analysis.file.filename.extension
    path = Rails.root.join("tmp", "#{SecureRandom.uuid}.#{extension}")

    File.open(path, "wb") do |f|
      f.write(analysis.file.download)
    end

    path.to_s
  end
end
